import CurfewKit
import EventKit
import Foundation
import OSLog
import UserNotifications
import WidgetKit

// Enforcement order is documented and kept in one lifecycle review unit.
// swiftlint:disable file_length

/// Engine-side internals of `CurfewAppModel` — the tick loop plus the
/// private helpers translating engine output into published state.
/// Split from actions/presentation so "why did lockout fire early?"
/// has one obvious file to open.
@MainActor
extension CurfewAppModel {
    /// How many seconds of activity log and reflections to keep: at least 400
    /// days, so the Journal's year view and year in review can read a whole
    /// calendar year and its comparison. See ``JournalRetention``.
    static let activityRetentionSeconds: TimeInterval = JournalRetention.activitySeconds

    /// The sequence is the enforcement invariant. Splitting it would hide the
    /// order in which state, durable lockout, effects, and status settle.
    /// Overwrites `state` (and keeps `lastEnforcedPhase` in lockstep) to
    /// establish a deterministic starting scenario — e.g. a test seeding
    /// ".dayOff" before calling `start()` to observe the transition it
    /// produces. Setting `state` directly without this would leave
    /// `lastEnforcedPhase` pointing at whatever phase existed before the
    /// override, so the next `tick()` could see a stale (or missing)
    /// transition. Not used by `tick()`/`displayTick()` themselves — those
    /// intentionally leave `lastEnforcedPhase` untouched until the armed
    /// tick's enforcement tail finishes.
    func seedState(_ newState: CurfewEvaluation) {
        state = newState
        lastEnforcedPhase = newState.phase
    }

    /// One enforcement cycle. Invoked by the 1 Hz timer and opportunistically
    /// after user actions that should take effect immediately (extension
    /// grant, override confirm, schedule swap).
    ///
    /// The order of operations within a tick matters:
    /// 1. Capture `previousPhase` before mutating `state`, so the transition
    ///    detector at the bottom can notice `working → locked`.
    /// 2. Refresh `currentTime` *once* so every downstream consumer agrees
    ///    on "now" for this tick.
    /// 3. Detect day rollover and reset daily grants (extension minutes,
    ///    snoozes) — must happen before the engine runs, else we'd count
    ///    yesterday's extensions against today.
    /// 4. Apply any pending schedule swap whose effective date has arrived.
    /// 5. Reset weekly budgets if the reset weekday has arrived.
    /// 6. Run the enforcement engine to produce a fresh evaluation.
    /// 7. Propagate derived effects: rotate lockout copy, toggle override
    ///    composer, fire warnings, toggle key tap, shutdown, overlays.
    func tick() {
        guard !isDemoSession || isBackgroundAcceptanceSession else { return }
        if privilegedHelperManager.maintenancePaused {
            displayTick()
            return
        }
        // Captured from `lastEnforcedPhase` — the phase this (armed) tick last
        // acted on — not from `state.phase` directly. `state.phase` can have
        // been silently re-derived any number of times by the disarmed
        // ``displayTick()`` since the last armed tick (e.g. between app launch
        // and `start()` arming), so reading it here would risk this tick
        // missing a transition that happened while disarmed. Diffing against
        // `lastEnforcedPhase` instead makes the detection immune to that.
        let previousPhase = lastEnforcedPhase
        backgroundServiceManager.refreshSupervisorHealthIfNeeded()
        #if DEBUG
            defer { recordBackgroundAcceptanceState() }
        #endif

        // Advance the clock and re-derive the observed display state. This half
        // is side-effect-free and also runs on its own (``displayTick()``) when
        // enforcement is disarmed, so the UI stays live without locking.
        refreshDisplayState()
        samplePresence()

        // Durable-deadline enforcement may swap `state` back to `.locked`
        // if the engine dropped lockout early (clock skew, schedule
        // weakening past the cooldown, or a manual record left from a
        // prior session). It runs after the engine assignment so any
        // change here is reflected in `propagatePhaseTransition` below.
        let activeDeadlineRecord = reconcileDurableLockoutDeadline()

        // Touch the heartbeat file so the privileged daemon can tell whether
        // the app is still running. Armed-only: the daemon's shutdown path
        // only matters once a durable deadline can exist, so a disarmed app
        // (dev builds, pre-onboarding, Curfew off) shouldn't write it every
        // second for nothing.
        touchAppHeartbeat(preloadedRecord: activeDeadlineRecord, hasPreloadedRecord: true)

        propagatePhaseTransition(from: previousPhase)
        writeDurableDeadlineIfEnteringLockout(previousPhase: previousPhase)

        activityRecorder.recordPhaseTransition(
            from: previousPhase,
            to: state.phase,
            at: currentTime
        )
        recordDayEndedByLockIfNeeded()
        reconcileOverrideComposerState(previousPhase: previousPhase)
        pruneUnavailableMCPRequests()
        notificationManager.voice = voice
        notificationManager.update(
            stage: state.warningStage,
            now: currentTime,
            alreadyFiredElsewhere: warningStagesFiredToday
        )
        let warningSecondsRemaining = WarningNoticeContent.secondsRemaining(
            lockDate: state.lockDate,
            minutesRemaining: state.minutesRemaining,
            now: currentTime
        )
        warningSoundPlayer.update(
            enabled: settings.warningFallbackSoundEnabled,
            stage: state.warningStage,
            secondsRemaining: warningSecondsRemaining,
            now: currentTime
        )
        recordWarningStageFiringIfNeeded()
        applyEnforcementEffects()
        checkCalendarCurfewOverlap()
        // After the phase settles, so a nudge is never sent for a phase the
        // engine is about to leave.
        evaluateDistractionWarning()
        // Last, so every transition this tick produced is already settled.
        // Observes only — see `CurfewAppModel+Audit.swift`.
        recordAuditTickState(previousPhase: previousPhase)
        publishObservedStatusIfDue()
        // Also last, and for the same reason. Event-driven reports already went
        // out above; this only covers the long quiet stretches, so a device that
        // has been `.working` all afternoon stays distinguishable from one that
        // stopped running at lunchtime.
        publishDeviceStatusHeartbeatIfDue()
        // After the durable lockout is reconciled, so a tick that enters a
        // lockout never repairs a helper.
        recoverHelpersAfterUpgradeIfNeeded()
    }

    /// Settle who owns enforcement this tick, then apply every effect that
    /// depends on that answer: the overlays, keyboard shield, health verdict,
    /// and shutdown workflow.
    ///
    /// Lifted out of `tick()` so the ordering constraint lives in one place.
    /// All four effects below decide what to do based on whether *this* build
    /// is the enforcer, so none of them may run before ownership is resolved.
    private func applyEnforcementEffects() {
        // Resolve who owns the single-enforcer lock before applying any blocking
        // effect, so the overlay, key shield, and shutdown below all agree on
        // whether this build is the one enforcing.
        reconcileEnforcementOwnership()
        // The visible, input-capturing screen must be ordered before shortcuts
        // are swallowed. Otherwise fullscreen work appears to stop responding
        // while Curfew is still drawing its lockout window.
        curfewStage.follow(self)
        // Interception refreshes permission before acting; health is polled on
        // the immediately following line so the banner sees the resulting tap
        // without polling Accessibility twice per tick.
        updateLockoutInterception(for: state.phase, refreshHealth: false)
        // Check the actual tap after starting/stopping it, so health and the
        // observed status mirror do not claim a lockout is healthy on a failed
        // installation or briefly report degradation before a successful one.
        pollAndUpdateEnforcementHealth()
        updateShutdownWorkflow()

        // Advance last so every use of `previousPhase` above (and any nested
        // call it makes) still sees the phase this tick transitioned *from*.
        lastEnforcedPhase = state.phase
    }

    private func propagatePhaseTransition(from previousPhase: EnforcementPhase) {
        if previousPhase != .locked, state.phase == .locked {
            lockoutMessage = EncouragementMessageCatalog.next(after: lockoutMessage, voice: voice)
        }
        // Raise / clear the morning + evening reflection gates off the same
        // transition the tick already computed.
        evaluateReflectionGates(previousPhase: previousPhase)
        // Publish the current lockout/warning snapshot so other devices
        // can align. Writing on every transition (not every tick) keeps
        // CloudKit churn minimal; null-out warningPhaseStarted when we
        // drop out of warning so joining devices don't see stale data.
        if previousPhase != state.phase {
            publishLockoutStateIfSyncActive(previous: previousPhase)
            // Publish the same transition to the curfew-sync coordinator, if
            // the user configured one. Best-effort and non-blocking by
            // construction — see `CurfewAppModel+StatusReporting.swift`. A
            // coordinator that is down, unreachable, or nonexistent changes
            // nothing about the lockout this line is reporting.
            publishDeviceStatus(trigger: .enforcementPhase)
        }
        // Reload widget timelines on both phase transitions and warning-
        // stage transitions. The old behaviour only covered phase, so a
        // widget viewed during warning escalation stayed on stale copy
        // until the lockout moment. Per-stage reloads keep the ring and
        // the label in sync with what the app thinks is happening.
        if previousPhase != state.phase || previousWarningStage != state.warningStage {
            // Refresh the live snapshot on the same events that reload the
            // widget — phase *and* warning-stage transitions — so the widget's
            // authoritative deadline/phase never lags the app by a stage.
            // (Extension/override grants sync it directly from their actions.)
            // Written before the reload so the new timeline reads this state.
            syncWidgetEnforcementSnapshot()
            if featureFlags.widgetKitEnabled {
                WidgetCenter.shared.reloadTimelines(ofKind: CurfewWidgetIdentity.kind)
            }
        }
        previousWarningStage = state.warningStage
        toggleRespawnGuardIfPhaseChanged(previousPhase: previousPhase)
    }

    // `checkCalendarCurfewOverlap()` — the "a meeting is about to collide with
    // curfew" prompt — now lives in `CurfewAppModel+CalendarOverlap.swift`.

    /// Resets the Convince Me composer when the device leaves lockout, and
    /// hides it if the weekly override budget is exhausted. Ticks after engine
    /// eval. The composer is shown by `beginOverrideRequest()`.
    func reconcileOverrideComposerState(previousPhase: EnforcementPhase) {
        if previousPhase == .locked, state.phase != .locked {
            isOverrideComposerVisible = false
            overrideReasonDraft = ""
            overrideRequestedAt = nil
            return
        }

        if state.phase == .locked, overridesRemaining == 0 {
            isOverrideComposerVisible = false
        }
    }

    /// Writes the current settings to the store. Separate from call
    /// sites so future batching / coalescing can plug in here.
    func persistSettings() {
        settingsStore.save(settings)
        syncWidgetSharedState()
        mirrorProtectedWorkPolicy()
    }

    /// Both budget trackers rebase before settings persist or sync.
    /// Reacts to `@Published settings` changes: rebuilds budget trackers
    /// on limit/weekday changes, replays the week's usage so counts
    /// don't jump, pushes to CloudKit, and toggles the MCP monitor/
    /// socket pair with the MCP master switch.
    func handleSettingsMutation(from oldValue: CurfewSettings) {
        let remoteEligibilityChanged = settings.schedule != oldValue.schedule
        let extensionConfigChanged = settings.resetWeekday != oldValue.resetWeekday
            || settings.extensionWeeklyLimit != oldValue.extensionWeeklyLimit
            || settings.extensionDurationMinutes != oldValue.extensionDurationMinutes
        if extensionConfigChanged {
            extensionTracker = rebasedRuntimeTracker(
                extensionTracker, weeklyLimit: settings.extensionWeeklyLimit,
                minutes: settings.extensionDurationMinutes
            )
            extensionsRemaining = extensionTracker.remaining
        }

        let overrideConfigChanged = settings.resetWeekday != oldValue.resetWeekday
            || settings.overrideWeeklyLimit != oldValue.overrideWeeklyLimit
            || settings.overrideDurationMinutes != oldValue.overrideDurationMinutes
        if overrideConfigChanged {
            overrideTracker = rebasedRuntimeTracker(
                overrideTracker, weeklyLimit: settings.overrideWeeklyLimit,
                minutes: settings.overrideDurationMinutes
            )
            overridesRemaining = overrideTracker.remaining
        }
        if extensionConfigChanged || overrideConfigChanged {
            persistRuntimeState()
        }

        persistSettings()
        guard !isDemoSession else { return }
        if SyncAuthorityResolver.allowsCloudKit(account: settings.accountSync) {
            cloudKitSyncEngine.push(settings)
        } else {
            accountSyncEngine.noteLocalSettingsChanged()
        }
        if remoteEligibilityChanged, settings.accountSync.isEnrolled {
            publishDeviceStatus(trigger: .configuration)
        }
        reconcileAccountEnrollmentChange(from: oldValue)

        reconcileMCPRuntime(from: oldValue)
    }

    private func reconcileAccountEnrollmentChange(from oldValue: CurfewSettings) {
        if settings.accountSync != oldValue.accountSync {
            reconcilePlusGatedModules()
        }
    }

    private func reconcileMCPRuntime(from oldValue: CurfewSettings) {
        // The MCP runtime is gated on BOTH the build-level feature flag and
        // the user-level setting. When the flag is off the start branch is
        // unreachable, so a setting toggle never spins up the monitor/socket
        // on a build that doesn't ship MCP.
        guard featureFlags.mcpServerEnabled, settings.mcpEnabled != oldValue.mcpEnabled else {
            return
        }
        if settings.mcpEnabled {
            mcpRequestMonitor.start()
            mcpSocketServer.start()
        } else {
            mcpRequestMonitor.stop()
            mcpSocketServer.stop()
        }
    }

    /// Toggles the CGEventTap that intercepts ⌘⇥ / ⌘Q / ⌘⌥Esc and the
    /// Spaces and Mission Control gestures during lockout. Called once per tick; tap lifecycle
    /// tracks enforcement.
    ///
    /// Gated on ``isEnforcingLockout`` rather than the phase alone: when another
    /// Curfew flavor already owns the lock this build is locked but standing by,
    /// so it must not install a competing key tap.
    func updateLockoutInterception(
        for phase: EnforcementPhase,
        refreshHealth: Bool = true
    ) {
        setAccessibilityTrusted(accessibilityAuthorization.isTrusted())
        if phase == .locked, isEnforcingLockout, isAccessibilityTrusted {
            lockoutKeyInterceptor.start()
        } else {
            lockoutKeyInterceptor.stop()
        }
        if refreshHealth {
            pollAndUpdateEnforcementHealth()
        }
    }

    /// Advances `ShutdownWorkflow` and republishes the countdown line.
    /// `isActiveDevice = !isUserIdle` so idle Macs get the short grace.
    func updateShutdownWorkflow(availability: Bool? = nil) {
        // Active-device test: during lockout the user is literally locked
        // out, so `!isUserIdle` is what actually matters — is the user
        // present at this Mac trying to save work? Fall through to
        // active=true when no DeviceRegistry context exists (single-
        // device builds) so behaviour stays the v0.1 default.
        let isActiveDevice = !isUserIdle
        // A demo session drives the real workflow, so it must never arm it.
        let isEnabled = !isDemoSession && settings.autoShutdownEnabled
            && (availability ?? ShutdownSupport.isAvailable)
        let context: ProtectedWorkContext =
            if isEnforcingLockout,
            isEnabled,
            shutdownWorkflow.needsProtectedWorkContext(at: currentTime) {
                protectedWorkContext()
            } else {
                ProtectedWorkContext(policy: settings.protectedWork)
            }
        shutdownWorkflow.update(
            now: currentTime,
            // Standing-by builds (another flavor owns the lock) must not drive
            // auto-shutdown, so this keys off enforcement, not phase alone.
            isLocked: isEnforcingLockout,
            isEnabled: isEnabled,
            delayMinutes: settings.autoShutdownDelayMinutes,
            controller: shutdownController,
            isActiveDevice: isActiveDevice,
            context: context
        )
        let nextStatusLine = shutdownWorkflow.statusLine(now: currentTime)
        if shutdownStatusLine != nextStatusLine {
            shutdownStatusLine = nextStatusLine
        }
    }

    /// `overrideReasonDraft` minus surrounding whitespace — used by the
    /// composer's character-count gate.
    var trimmedOverrideReason: String {
        overrideReasonDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Best-effort device name, stamped onto `OverrideEvent` writes so
    /// the Devices panel and retrospective can attribute overrides.
    func currentDeviceName() -> String {
        if let localized = Host.current().localizedName, !localized.isEmpty {
            return localized
        }
        if !ProcessInfo.processInfo.hostName.isEmpty {
            return ProcessInfo.processInfo.hostName
        }
        return "Unknown Device"
    }

    /// `YYYY-M-D` token used by the tick loop to detect calendar
    /// rollover without subscribing to `NSCalendar`'s notification.
    static func dayToken(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }

    /// Seeds `state` at app-model init — before `tick()` runs. Returns
    /// `.dayOff` pre-onboarding so a half-configured schedule never
    /// fires warnings on first launch.
    static func initialEvaluation(
        settings: CurfewSettings,
        automaticScheduleEnabled: Bool = true,
        now: Date,
        enforcementEngine: CurfewEnforcementEngine,
        extensionMinutes: Int = 0,
        overrideUntil: Date? = nil
    ) -> CurfewEvaluation {
        guard settings.hasCompletedInitialSetup else {
            return .dayOff
        }

        return enforcementEngine.evaluate(
            at: now,
            schedule: automaticScheduleEnabled ? settings.schedule : .allDaysOff,
            extensionMinutesGrantedToday: extensionMinutes,
            overrideUntil: overrideUntil,
            warningIntervals: settings.warningIntervals
        )
    }

    /// Day-rollover bookkeeping: resets daily grant counters, the
    /// calendar-overlap dedup, the cross-device warning-stage set, runs
    /// the activity retention trim, and re-verifies the persisted Pro
    /// license so a tampered UserDefaults can't keep Pro alive forever.
    func handleDayRollover(to nextDayToken: String) {
        currentDayToken = nextDayToken
        extensionMinutesGrantedToday = 0
        snoozeMinutesGrantedToday = 0
        persistRuntimeState()
        curfewOverlapPromptFiredForEventID = nil
        warningStagesFiredToday.removeAll()
        warningStagesFiredDayToken = nextDayToken
        activityRecorder.trim(
            olderThan: Self.activityRetentionSeconds,
            now: currentTime
        )
        resetReflectionGatesForNewDay()
        licenseGate.reverifyStoredKey()
        // A subscription key can lapse without the stored string changing (its
        // `expiresAt` simply passes), so `$activatedKey` never fires and the
        // Combine-driven reconcile won't run. Reconcile explicitly here — it is
        // idempotent — so the Plus-gated engines stop when a subscription
        // expires, even with no network. Then try to pull a renewed key.
        reconcilePlusGatedModules()
        refreshSubscriptionLicenseIfNeeded()
    }

    /// Active work minutes accumulated today; hours-based enforcement reads this.
    /// Memoises today's fetched events by `(startOfDay, mutationCount)` so 1 Hz
    /// ticks in `.hours` mode avoid repeating the SQLite query when nothing wrote.
    func workedMinutesToday(at now: Date) -> Int {
        let startOfDay = Calendar.current.startOfDay(for: now)
        let mutations = activityRecorder.mutationCount
        let events: [ActivityEvent]
        if let cached = runtimeState.todayActivityCache,
           cached.startOfDay == startOfDay,
           cached.mutationCount == mutations {
            events = cached.events
        } else {
            events = activityRecorder.events(in: startOfDay ... now)
            runtimeState.todayActivityCache = TodayActivityCache(
                startOfDay: startOfDay,
                mutationCount: mutations,
                events: events
            )
        }
        return WorkTimeAggregator.activeMinutesToday(
            now: now,
            events: events,
            idleWindows: [],
            calendar: .current
        )
    }
}
