import CurfewKit
import Foundation

/// The reflection-gate runtime held by `CurfewAppModel`, bundled into one value
/// so the model carries a single new stored property rather than several loose
/// ones (which the file-length budget will not absorb).
///
/// - `recorder` is the content store, injected so tests get the null object and
///   production gets the SQLite-backed ``ReflectionRecorder`` (set in the Setup
///   convenience init). Declared first so the memberwise init can take it alone.
/// - `configuration` is the user-editable prompts + per-gate toggles (loaded
///   from the settings store on init, persisted on edit).
/// - `isEveningReflectionPending` drives the evening card inside
///   ``LockoutScreenView`` — true from `→ locked` until the user saves or skips.
/// - `isDaybreakPresented` drives the Sunrise gate — true from the day's first
///   session until the person starts the day. (The name predates Sunrise and
///   is kept because the lock and overlay code read it.)
/// - `gatesResolvedToday` records which gates have been handled today so
///   neither re-prompts; reset on day rollover and seeded at init.
struct ReflectionRuntimeState {
    var recorder: any ReflectionRecording = NullReflectionRecording()
    /// Answers to checkpoints that other devices on the account asked.
    var syncedCheckpoints = SyncedCheckpointStore(url: nil)
    /// Early unlocks the Journal shows beside this Mac's own overrides.
    var syncedUnlocks = SyncedUnlockStore(url: nil)
    var configuration: ReflectionConfiguration = .default
    var isEveningReflectionPending = false
    var isDaybreakPresented = false
    /// The working day began but an override is still running, so the Sunrise
    /// gate opens when it ends.
    var isMorningGateDue = false
    var gatesResolvedToday: Set<ReflectionGate> = []
    /// When another device on the account was last unlocked for the morning.
    var morningReleasedAt: Date?
    var eveningLockDate: Date?
    var scheduledInterval: DateInterval?
    /// What the schedule alone says, before a remote hold changes the phase.
    var scheduledPhase: EnforcementPhase?
    #if DEBUG
        var demoRestClock: DemoRestClock?
    #endif
    var morningDraft = ReflectionDraft(prompts: ReflectionConfiguration.default.morningPrompts)
    var eveningDraft = ReflectionDraft(prompts: ReflectionConfiguration.default.eveningPrompts)
}

/// Reflection-gate behaviour for `CurfewAppModel`: deciding when Sunrise and
/// the evening (sundown) gate appear, persisting answers, and keeping each
/// gate to at most one prompt per day.
///
/// The gates are driven off the same phase transitions the tick loop already
/// computes (`→ working` for morning, `→ locked` for evening) rather than a
/// separate timer, so reflection state always agrees with enforcement state.
@MainActor
extension CurfewAppModel {
    /// Seeds ``ReflectionRuntimeState/gatesResolvedToday`` from the store at startup so a
    /// reflection already saved earlier today (before an app relaunch) does
    /// not re-prompt. Called from `completeInitialization`. One fetch covers
    /// both gates.
    func seedReflectionGatesResolvedToday() {
        let calendar = Calendar.current
        let journal = JournalCalendar(calendar: calendar)
        let morningDay = journal.workingDay(forMorning: currentTime)
        let eveningDay = journal.workingDay(forEvening: currentTime)
        let lookback = min(morningDay, eveningDay)
        for reflection in reflectionState.recorder.reflections(in: lookback ... currentTime) {
            switch reflection.gate {
            case .morning:
                if calendar.isDate(
                    journal.workingDay(forMorning: reflection.timestamp), inSameDayAs: morningDay
                ) {
                    reflectionState.gatesResolvedToday.insert(.morning)
                }
            case .evening:
                if calendar.isDate(
                    journal.workingDay(forEvening: reflection.timestamp), inSameDayAs: eveningDay
                ) {
                    reflectionState.gatesResolvedToday.insert(.evening)
                }
            }
        }
    }

    /// Read-only convenience over ``ReflectionRuntimeState/configuration`` so
    /// surfaces (settings panel, prompt lookups) can read the config without
    /// reaching through `reflectionState`. Writes go through
    /// ``updateReflectionConfiguration(_:)``.
    var reflectionConfiguration: ReflectionConfiguration {
        reflectionState.configuration
    }

    /// A Markdown journal of the reflections in the week containing `date`,
    /// ready to write to disk or share. Delegates to ``ReflectionExport``.
    func exportReflectionsMarkdown(inWeekOf date: Date) -> String {
        ReflectionExport.markdown(reflections(inWeekOf: date))
    }

    /// Structured JSON of the reflections in the week containing `date`.
    func exportReflectionsJSON(inWeekOf date: Date) -> String {
        ReflectionExport.json(reflections(inWeekOf: date))
    }

    /// All reflections recorded in the calendar week containing `date`
    /// (aligned to the locale's first weekday). Ordered
    /// ascending by timestamp. Feeds the Journal's reflections section.
    ///
    /// Memoised by `(recorderIdentity, weekStart, mutationCount)` so SwiftUI
    /// body passes within the same week and write epoch avoid re-querying SQLite.
    func reflections(inWeekOf date: Date) -> [Reflection] {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfDay)
        let daysBack = (weekday - calendar.firstWeekday + 7) % 7
        let weekStart = calendar.date(byAdding: .day, value: -daysBack, to: startOfDay)
            ?? startOfDay
        let key = WeeklyReflectionsCacheKey(
            recorderID: ObjectIdentifier(reflectionState.recorder as AnyObject),
            weekStart: weekStart,
            mutationCount: reflectionState.recorder.mutationCount
        )
        if let cached = runtimeState.cachedWeeklyReflections,
           runtimeState.cachedWeeklyReflectionsKey == key {
            return cached
        }
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
        let entries = reflectionState.recorder.reflections(in: weekStart ... weekEnd)
        runtimeState.cachedWeeklyReflectionsKey = key
        runtimeState.cachedWeeklyReflections = entries
        return entries
    }

    /// Decides whether either gate should appear, given the phase we just
    /// transitioned from. Invoked from `propagatePhaseTransition` so it runs
    /// exactly on transitions, not every tick.
    ///
    /// - Sunrise fires when we cross into `.working` (the day's unlock / first
    ///   session), it is enabled, unresolved today and has a step to show.
    ///   Startup calls this with `.dayOff`, so a cold start or relaunch during
    ///   the working day with the morning unanswered also opens it.
    ///   An override still running at unlock delays the gate until it ends.
    /// - Crossing into `.working` with no gate to show releases any Sunrise
    ///   display hold, so the Mac never sits lit on an empty desktop.
    /// - Evening fires when we cross into `.locked` (sundown), the evening gate
    ///   is enabled, and it is unresolved today.
    func evaluateReflectionGates(previousPhase: EnforcementPhase) {
        if state.phase != .working {
            reflectionState.isMorningGateDue = false
        } else if previousPhase != .working {
            reflectionState.isMorningGateDue = true
        }
        let opensMorningGate = reflectionState.isMorningGateDue
            && !isTemporaryRestRelease && hasMorningBegun
        if opensMorningGate {
            reflectionState.isMorningGateDue = false
            presentMorningGateIfUnresolved()
        }
        if opensMorningGate || (previousPhase != .working && state.phase == .working),
           !reflectionState.isDaybreakPresented {
            dismissSunrisePresentation()
        }

        if reflectionConfiguration.eveningEnabled,
           previousPhase != .locked, state.phase == .locked {
            let journal = JournalCalendar(calendar: .current)
            let targetDay = journal.workingDay(forEvening: state.lockDate ?? currentTime)
            let draftDay = reflectionState.eveningLockDate.map {
                journal.workingDay(forEvening: $0)
            }
            let sameWorkingNight = draftDay == targetDay
            let preservesDraft = sameWorkingNight
                && reflectionState.eveningDraft.hasMeaningfulContent
            if !preservesDraft,
               !reflectionState.gatesResolvedToday.contains(.evening),
               state.lockDate == nil || state.lockDate != reflectionState.eveningLockDate {
                reflectionState.eveningLockDate = state.lockDate
                reflectionState.eveningDraft = ReflectionDraft(
                    prompts: reflectionConfiguration.eveningPrompts
                )
                reflectionState.isEveningReflectionPending = true
            }
        } else if previousPhase == .locked,
                  state.phase == .working || state.phase == .dayOff,
                  !isTemporaryRestRelease,
                  !reflectionState.eveningDraft.hasMeaningfulContent {
            // Clear untouched evening forms on unlock so stale pending state
            // never lingers into the next night.
            reflectionState.isEveningReflectionPending = false
        }

        // Leaving the working window with the sunrise overlay still up (e.g.
        // the user never touched it before curfew) — dismiss it so it never
        // lingers into a warning or lockout screen, and mark it resolved so it
        // cannot resurrect later today. Without this, a "Convince Me" override
        // granted from lockout flips the phase back to `.working`, which the
        // check above reads as a fresh `→ working` transition and re-raises
        // the full-screen morning overlay hours into the night.
        //
        // A remote hold during the working day is not tonight's curfew. A
        // relaunch opens the gate before its first tick finds the hold, so
        // the morning stays unresolved and the gate returns on release.
        if state.phase != .working, reflectionState.isDaybreakPresented {
            reflectionState.isDaybreakPresented = false
            if state.phase != .locked || reflectionState.scheduledPhase != .working {
                reflectionState.gatesResolvedToday.insert(.morning)
            }
        }
    }

    /// Whether the scheduled night is over. The day after a day off has no
    /// night, so it begins at its usual morning time and not at midnight.
    private var hasMorningBegun: Bool {
        if let night = reflectionState.scheduledInterval, currentTime < night.end {
            return false
        }
        guard let morning = effectiveSchedule.morningAfterDayOff(on: currentTime) else {
            return true
        }
        return currentTime >= morning
    }

    private func presentMorningGateIfUnresolved() {
        guard reflectionConfiguration.morningEnabled,
              !reflectionState.gatesResolvedToday.contains(.morning) else { return }
        guard !isMorningOpenElsewhere else {
            reflectionState.gatesResolvedToday.insert(.morning)
            return
        }
        let pages = currentSunrisePages()
        guard !pages.isEmpty else { return }
        prepareSunriseGate(pages: pages)
        reflectionState.isDaybreakPresented = true
    }

    /// Persists a completed reflection for `gate`, writes the activity-log
    /// marker, marks the gate resolved for today, and dismisses its surface.
    /// `answers` come straight from the gate's input controls.
    func saveReflection(gate: ReflectionGate, answers: [ReflectionAnswer]) {
        guard isReflectionPending(gate) else { return }
        let reflection = Reflection(
            timestamp: gate == .evening ? eveningAnchorDate : currentTime,
            gate: gate,
            answers: answers
        )
        recordAndPublish(reflection)
        activityRecorder.recordReflectionRecorded(gate: gate, at: currentTime)
        resolveReflectionGate(gate)
        if gate == .morning {
            publishMorningRelease(.satisfied)
        }
    }

    /// Dismisses `gate` without recording anything — the lenient "skip" path.
    /// The gate stays resolved for the rest of the day so it does not re-nag.
    func skipReflection(gate: ReflectionGate) {
        let opensMorning = gate == .morning && reflectionState.isDaybreakPresented
        resolveReflectionGate(gate)
        if opensMorning {
            publishMorningRelease(.override)
        }
    }

    /// Closes whichever gate is up, unanswered, for the rest of the day.
    func leaveGate() {
        if beat.isSunrise {
            skipReflection(gate: .morning)
        } else if beat.isEvening {
            skipReflection(gate: .evening)
        }
    }

    /// Marks `gate` handled for today and clears whichever surface presented
    /// it. Shared by the save and skip paths, and by an unlock on another device.
    func resolveReflectionGate(_ gate: ReflectionGate) {
        // An evening draft belongs to its lock occurrence, even when resolved
        // after midnight. Its journal timestamp and suppression share that day.
        let occurrence = gate == .evening ? eveningAnchorDate : currentTime
        if Calendar.current.isDate(occurrence, inSameDayAs: currentTime) {
            reflectionState.gatesResolvedToday.insert(gate)
        }
        switch gate {
        case .morning:
            dismissSunrisePresentation()
            reflectionState.isDaybreakPresented = false
        case .evening:
            reflectionState.isEveningReflectionPending = false
            // Refresh Sunrise pages so a newly saved "left for next time" note
            // from carryover appears right away on the waiting morning gate.
            if reflectionState.isDaybreakPresented, state.phase == .working {
                prepareSunriseGate(pages: currentSunrisePages())
            }
        }
        // Closing a form must take its scene down immediately, including while
        // enforcement is disarmed and no enforcement tick will run.
        curfewStage.follow(self)
    }

    func isReflectionPending(_ gate: ReflectionGate) -> Bool {
        switch gate {
        case .morning: reflectionState.isDaybreakPresented
        case .evening: reflectionState.isEveningReflectionPending
        }
    }

    func reflectionDraft(for gate: ReflectionGate) -> ReflectionDraft {
        switch gate {
        case .morning: reflectionState.morningDraft
        case .evening: reflectionState.eveningDraft
        }
    }

    /// Persists an edited reflection configuration and republishes it. Called
    /// by the reflection settings panel.
    func updateReflectionConfiguration(_ configuration: ReflectionConfiguration) {
        reflectionState.configuration = configuration
        settingsStore.saveReflectionConfiguration(configuration)
    }

    /// Day-rollover reset: refreshes daily suppression without dismissing an
    /// active session or discarding input, and trims old reflections to the
    /// shared 52-week retention window. Called from `handleDayRollover`.
    func resetReflectionGatesForNewDay() {
        reflectionState.gatesResolvedToday.removeAll()
        // Calendar accounting may reset, but an open form belongs to its session.
        reflectionState.recorder.trim(
            olderThan: Self.activityRetentionSeconds,
            now: currentTime
        )
    }
}

/// Cache key triple for ``CurfewAppModel/reflections(inWeekOf:)`` — declared at
/// file scope so it is `Equatable` without actor inference.
struct WeeklyReflectionsCacheKey: Equatable {
    let recorderID: ObjectIdentifier
    let weekStart: Date
    let mutationCount: Int
}
