import CurfewKit
import Foundation
import ServiceManagement

/// Keeps first-run progress so setup reopens where the person left it.
struct SetupProgressStore {
    static let key = "curfew.initialSetupProgress.v1"
    let defaults: UserDefaults

    func load() -> InitialSetupProgress? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(InitialSetupProgress.self, from: data)
    }

    func save(_ progress: InitialSetupProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}

/// First-run setup support: health gating, the schedule step, tonight's
/// curfew, the preview's inputs, progress and completion.
@MainActor
extension CurfewAppModel {
    // MARK: Health

    /// Health warnings stay hidden until setup has completed: before then the
    /// person has not been asked for anything, so nothing is "wrong" yet.
    var showsHealthWarnings: Bool {
        settings.hasCompletedInitialSetup
    }

    /// The health every surface shows: the menu bar icon, the popover, Today
    /// and Settings. Enforcement itself keeps using `enforcementHealth`.
    var presentedEnforcementHealth: EnforcementHealth {
        showsHealthWarnings ? enforcementHealth : .active
    }

    /// One plain sentence about what is weaker without the Curfew helper, or
    /// `nil` when it is installed or this build has no helper.
    var helperAbsenceNote: String? {
        guard featureFlags.privilegedHelperEnabled,
              privilegedHelperManager.daemonStatus != .enabled else { return nil }
        return GettingStartedCopy.helperAbsentNote
    }

    /// Opens Privacy & Security, Accessibility, without the system prompt.
    /// The drag panel adds Curfew to the list instead.
    func openAccessibilityPaneForSetup() {
        guard !isDemoSession else { return }
        accessibilityAuthorization.openSettings()
    }

    /// Opens Login Items so the person can approve the Curfew helper.
    func openHelperApprovalSettings() {
        guard !isDemoSession, !RuntimeEnvironment.isUnitTestHost else { return }
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: Schedule step

    var setupScheduleDraft: SetupScheduleDraft {
        .prefilled(from: editableSchedule)
    }

    /// Writes the chosen week through the ordinary schedule path. Before setup
    /// completes that path applies immediately and arms nothing.
    func applySetupSchedule(_ draft: SetupScheduleDraft) {
        queueScheduleUpdate(draft.schedule(basedOn: editableSchedule))
    }

    /// The next curfew after `now`, or `nil` when setup chose no schedule or
    /// every day is off.
    func nextCurfew(
        after now: Date,
        usesWeeklySchedule: Bool,
        calendar: Calendar = .current
    ) -> Date? {
        guard usesWeeklySchedule else { return nil }
        return Self.nextCurfew(in: settings.schedule, after: now, calendar: calendar)?.lock
    }

    /// When this Mac unlocks after its next curfew.
    func nextUnlock(
        after now: Date,
        usesWeeklySchedule: Bool,
        calendar: Calendar = .current
    ) -> Date? {
        guard usesWeeklySchedule else { return nil }
        return Self.nextCurfew(in: settings.schedule, after: now, calendar: calendar)?.unlock
    }

    /// Inputs for the lock preview. Reads the schedule; writes nothing.
    func lockPreviewContent(
        now: Date,
        usesWeeklySchedule _: Bool,
        calendar: Calendar = .current
    ) -> LockPreviewContent {
        if let next = Self.nextCurfew(in: settings.schedule, after: now, calendar: calendar) {
            return LockPreviewContent(curfew: next.lock, unlock: next.unlock)
        }
        return LockPreviewContent(curfew: now, unlock: now.addingTimeInterval(13 * 3600))
    }

    nonisolated static func nextCurfew(
        in schedule: WeeklySchedule,
        after now: Date,
        calendar: Calendar
    ) -> (lock: Date, unlock: Date)? {
        let today = calendar.startOfDay(for: now)
        for offset in 0 ... 7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let weekday = Weekday(rawValue: calendar.component(.weekday, from: day))
            else { continue }
            let rule = schedule.rule(for: weekday)
            // A curfew saved past midnight (1440 or more) falls on the next day.
            let lockClock = rule.lockMinutes % 1440
            guard !rule.isDayOff,
                  let lockDay = calendar.date(
                      byAdding: .day, value: rule.lockMinutes / 1440, to: day
                  ),
                  let lock = calendar.date(
                      bySettingHour: lockClock / 60,
                      minute: lockClock % 60,
                      second: 0,
                      of: lockDay
                  ),
                  lock > now,
                  let unlockDay = calendar.date(
                      byAdding: .day,
                      value: rule.unlockMinutes <= lockClock ? 1 : 0,
                      to: lockDay
                  ),
                  let unlock = calendar.date(
                      bySettingHour: rule.unlockMinutes / 60,
                      minute: rule.unlockMinutes % 60,
                      second: 0,
                      of: unlockDay
                  )
            else { continue }
            return (lock, unlock)
        }
        return nil
    }

    // MARK: Progress and completion

    var setupProgressStore: SetupProgressStore {
        SetupProgressStore(defaults: settingsStore.storageDefaults)
    }

    /// The flow setup should show now: the summary once completed, otherwise
    /// the saved step.
    func loadSetupFlow() -> FirstRunFlow {
        if settings.hasCompletedInitialSetup {
            if let progress = setupProgressStore.load(), progress.isUnfinishedAfterCommit {
                return .continuing(progress, isAccessibilityGranted: isAccessibilityTrusted)
            }
            return .returningUser(isAccessibilityGranted: isAccessibilityTrusted)
        }
        return setupProgressStore.load().map(FirstRunFlow.resuming) ?? FirstRunFlow()
    }

    /// Saves where setup is. After the commit only a first walk-through is
    /// saved, so a review never reopens on its own at launch.
    func saveSetupProgress(_ flow: FirstRunFlow) {
        if settings.hasCompletedInitialSetup, !flow.isCommitted || flow.isReview {
            return
        }
        setupProgressStore.save(flow.progress)
    }

    /// Completes setup with the flow's explicit schedule choice. A returning
    /// person's setup is already complete, so there is nothing to arm.
    @discardableResult
    func commitSetup(
        _ flow: FirstRunFlow,
        confirmedImmediateLock: Bool = false,
        at now: Date = Date()
    ) -> ScheduleActivationOutcome {
        if settings.hasCompletedInitialSetup {
            return .activated
        }
        guard let choice = flow.scheduleChoice else { return .unavailable }
        return completeInitialSetup(
            choice: choice,
            confirmedImmediateLock: confirmedImmediateLock,
            at: now
        )
    }

    /// Closes setup and opens Today. Setup is walked through, so it no longer
    /// reopens at launch.
    func finishGettingStarted() {
        setupProgressStore.clear()
        dismissGettingStarted()
        appRouter.openWindow(id: MainWorkspaceSection.windowID)
    }
}

/// What setup's later screens change: the questions, the warnings, opening
/// at login and the menu bar icon. Each writes the same settings Settings
/// does, so nothing set here is special to setup.
@MainActor
extension CurfewAppModel {
    static let menuBarIconKey = "curfew.menuBarIconVisible.v1"

    /// The preset the questions for `gate` match, or `nil` for the person's
    /// own set.
    func reflectionPreset(for gate: ReflectionGate) -> ReflectionPreset? {
        let configuration = reflectionConfiguration
        return ReflectionPreset.matching(
            configuration.prompts(for: gate),
            enabled: configuration.isEnabled(gate),
            in: gate == .evening ? ReflectionPreset.evening : ReflectionPreset.morning
        )
    }

    func applyReflectionPreset(_ preset: ReflectionPreset, gate: ReflectionGate) {
        updateReflectionConfiguration(preset.applied(to: reflectionConfiguration, gate: gate))
    }

    func applyWarningPreset(_ preset: WarningPreset) {
        settings.warningIntervals = preset.intervals.normalized
    }

    /// Whether Curfew opens when the person logs in.
    var opensAtLogin: Bool {
        privilegedHelperManager.loginItemStatus == .enabled
    }

    /// Registers or removes Curfew as a login item. The demo fixture and test
    /// hosts never touch the system's login items.
    func setOpensAtLogin(_ isOn: Bool) {
        guard !isDemoSession, !RuntimeEnvironment.isUnitTestHost else { return }
        if isOn {
            privilegedHelperManager.registerLoginItem()
        } else {
            privilegedHelperManager.unregisterLoginItem()
        }
    }

    func setMenuBarIconVisible(_ isVisible: Bool) {
        showsMenuBarIcon = isVisible
        settingsStore.storageDefaults.set(isVisible, forKey: Self.menuBarIconKey)
    }
}
