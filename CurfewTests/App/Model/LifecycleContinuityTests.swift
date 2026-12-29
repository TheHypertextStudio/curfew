@testable import Curfew
import CurfewAtmosphere
@testable import CurfewKit
import Foundation
import Testing

/// End-to-end continuity tests for drafts, working-day anchors, midnight
/// rollover, override return, morning carryover ordering, and sky handoff.
@MainActor
struct LifecycleContinuityTests {
    private let calendar = Calendar.current

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 16) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 11, day: day, hour: hour, minute: minute
        ))!
    }

    private func makeModel(
        now: Date,
        lockMinutes: Int = 18 * 60,
        unlockMinutes: Int = 7 * 60,
        recorder: (any ActivityRecording)? = nil
    ) -> CurfewAppModel {
        let defaults = UserDefaults(suiteName: "CurfewContinuity.\(UUID().uuidString)")!
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = store.load()
        settings.hasCompletedInitialSetup = true
        settings.autoShutdownEnabled = false
        for weekday in Weekday.allCases {
            settings.schedule.rules[weekday] = DayRule(
                isDayOff: false, lockMinutes: lockMinutes, unlockMinutes: unlockMinutes
            )
        }
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)
        let model = CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: recorder ?? NullActivityRecording(),
            lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore(),
            keyboardShield: KeyboardShieldSpy(),
            runtimeNow: now, enforcementClock: { now }
        )
        model.reflectionState.recorder = InMemoryReflectionRecording()
        model.currentTime = now
        return model
    }

    @Test("Evening draft One Thing selection counts as meaningful content and survives")
    func eveningDraftOneThingDoneCountsAsMeaningful() {
        let prompt = ReflectionPrompt(text: "Left for next time", kind: .text)
        let draft = ReflectionDraft(prompts: [prompt])
        #expect(!draft.hasMeaningfulContent)

        draft.oneThingText = "Ship PR #330"
        draft.oneThingDone = true
        #expect(draft.hasMeaningfulContent)

        let model = makeModel(now: at(21, 0))
        model.reflectionState.isEveningReflectionPending = true
        model.reflectionState.eveningDraft = draft
        #expect(model.beatInputs.hasEveningDraft)
    }

    @Test("Clearing text in a draft does not trigger a phantom morning carryover")
    func clearingTextInEveningDraftRemovesEmptyCarryover() {
        let prompt = ReflectionPrompt(text: "Left for next time", kind: .text)
        let draft = ReflectionDraft(prompts: [prompt])
        draft.values[prompt.id] = .text("Draft")
        #expect(draft.hasMeaningfulContent)

        draft.values[prompt.id] = .text("   ")
        #expect(!draft.hasMeaningfulContent)

        draft.values[prompt.id] = .text("")
        #expect(!draft.hasMeaningfulContent)
    }

    @Test("Evening carryover resolves before Sunrise and preserves yesterday's One Thing")
    func eveningCarryoverRunsBeforeSunriseAndPreservesYesterdaysOneThing() throws {
        var inputs = BeatInputs(now: at(7, 5, day: 17))
        inputs.phase = .working
        inputs.isDaybreakPresented = true
        inputs.isEveningReflectionPending = true
        inputs.hasEveningDraft = true
        let resolved = CurfewBeatResolver.resolve(inputs)
        #expect(resolved.isEvening)

        let store = try ActivityTestSupport.makeEphemeralStore(label: "carryover-one-thing")
        let model = makeModel(now: at(9, 0, day: 16), recorder: ActivityRecorder(store: store))
        model.saveTodaysOneThing("Yesterday's goal")

        model.currentTime = at(21, 0, day: 16)
        model.reflectionState.eveningLockDate = at(18, 0, day: 16)
        model.reflectionState.scheduledInterval = DateInterval(
            start: at(18, 0, day: 16), end: at(7, 0, day: 17)
        )
        model.reflectionState.isEveningReflectionPending = true

        // Unlock arrives at 07:05 the next morning.
        model.currentTime = at(7, 5, day: 17)
        model.state = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 655,
            canRequestExtension: false, lockDate: at(18, 0, day: 17),
            unlockDate: at(7, 0, day: 18)
        )
        model.saveTodaysOneThing("Today's goal")

        let closeOut = EveningCloseOut(oneThing: "Yesterday's goal", oneThingDone: true)
        model.saveEveningCloseOut(answers: [], closeOut: closeOut)

        let yesterday = calendar.startOfDay(for: at(12, 0, day: 16))
        let today = calendar.startOfDay(for: at(12, 0, day: 17))
        let records = model.journalDayRecords(in: yesterday ... at(12, 0, day: 17))
        #expect(records.first { $0.day == yesterday }?.oneThingDone == true)
        #expect(records.first { $0.day == today }?.oneThingDone == nil)
    }

    @Test("Ticking Today's One Thing between 00:00 and 03:59 AM writes to today")
    func earlyMorningTodayOneThingTickWritesToToday() throws {
        let store = try ActivityTestSupport.makeEphemeralStore(label: "early-one-thing")
        let model = makeModel(now: at(3, 30, day: 17), recorder: ActivityRecorder(store: store))
        model.state = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 600,
            canRequestExtension: false, lockDate: at(18, 0, day: 17),
            unlockDate: at(7, 0, day: 18)
        )
        #expect(model.saveTodaysOneThing("Early morning focus"))
        model.currentTime = at(3, 45, day: 17)
        model.setOneThingDone(true)
        #expect(model.todaysOneThing?.isDone == true)
    }

    @Test("Close-out pre-seeds already-ticked One Thing and Skip discards a tapped answer")
    func eveningCloseOutPreSeedsAndSkipDiscards() throws {
        let store = try ActivityTestSupport.makeEphemeralStore(label: "closeout-preseed")
        let model = makeModel(now: at(9, 0, day: 16), recorder: ActivityRecorder(store: store))
        model.saveTodaysOneThing("Finish review")
        model.setOneThingDone(true)

        model.currentTime = at(19, 0, day: 16)
        model.reflectionState.eveningLockDate = at(18, 0, day: 16)
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .none, minutesRemaining: 0,
            canRequestExtension: false, lockDate: at(18, 0, day: 16),
            unlockDate: at(7, 0, day: 17)
        )
        let status = model.eveningOneThingStatus
        #expect(status?.text == "Finish review")
        #expect(status?.done == true)

        model.reflectionState.isEveningReflectionPending = true
        model.reflectionState.eveningDraft.oneThingText = "Finish review"
        model.reflectionState.eveningDraft.oneThingDone = false
        model.skipReflection(gate: .evening)

        let today = calendar.startOfDay(for: at(12, 0, day: 16))
        let record = model.journalDayRecords(in: today ... at(20, 0, day: 16)).first {
            $0.day == today
        }
        // Skip must NOT overwrite the earlier daytime tick with `false`.
        #expect(record?.oneThingDone == true)
    }

    @Test("Midnight rollover and override return preserve a non-empty evening draft")
    func midnightRolloverAndOverrideReturnPreserveDraft() {
        let model = makeModel(now: at(22, 30, day: 16))
        let prompt = ReflectionPrompt(text: "Left for next time", kind: .text)
        model.reflectionState.configuration.eveningPrompts = [prompt]
        model.reflectionState.eveningLockDate = at(18, 0, day: 16)
        model.reflectionState.isEveningReflectionPending = true
        let draft = ReflectionDraft(prompts: [prompt])
        draft.values[prompt.id] = .text("Finish doc review")
        model.reflectionState.eveningDraft = draft

        model.currentTime = at(0, 5, day: 17)
        model.resetReflectionGatesForNewDay()
        // Override ends back into lock after midnight.
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .none, minutesRemaining: 0,
            canRequestExtension: false, lockDate: at(0, 5, day: 17),
            unlockDate: at(7, 0, day: 17)
        )
        model.evaluateReflectionGates(previousPhase: .working)

        #expect(model.reflectionState.eveningDraft.values[prompt.id] == .text("Finish doc review"))
    }

    @Test("Post-midnight relaunch finds last night's completed evening reflection")
    func postMidnightRelaunchDoesNotRepromptEvening() {
        let model = makeModel(now: at(22, 30, day: 16))
        model.reflectionState.recorder.record(Reflection(
            timestamp: at(22, 30, day: 16), gate: .evening, answers: []
        ))
        model.reflectionState.gatesResolvedToday.removeAll()
        model.currentTime = at(1, 0, day: 17)
        model.seedReflectionGatesResolvedToday()
        #expect(model.reflectionState.gatesResolvedToday.contains(.evening))
    }

    @Test("Unlocking with an untouched evening close-out clears pending state")
    func untouchedEveningCloseOutClearsPendingOnUnlock() {
        let model = makeModel(now: at(22, 0, day: 16))
        model.reflectionState.isEveningReflectionPending = true
        model.reflectionState.eveningDraft = ReflectionDraft(prompts: [
            ReflectionPrompt(text: "Notes", kind: .text)
        ])
        model.currentTime = at(7, 0, day: 17)
        model.state = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 660,
            canRequestExtension: false, lockDate: at(18, 0, day: 17),
            unlockDate: at(7, 0, day: 18)
        )
        model.evaluateReflectionGates(previousPhase: .locked)
        #expect(!model.reflectionState.isEveningReflectionPending)
    }

    @Test("Companion snapshot matches active anchored lock date after Call it a day")
    func restCompanionSnapshotUsesAnchoredOrEffectiveLockDate() {
        let model = makeModel(now: at(16, 15, day: 16))
        let earlyLock = at(16, 0, day: 16)
        let unlock = at(7, 0, day: 17)
        model.reflectionState.scheduledInterval = DateInterval(start: earlyLock, end: unlock)
        model.reflectionState.eveningLockDate = earlyLock
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .none, minutesRemaining: 0,
            canRequestExtension: false, lockDate: earlyLock, unlockDate: unlock
        )
        let snapshot = model.restCompanionSnapshot
        #expect(snapshot.lockDate == earlyLock)
        #expect(snapshot.unlockDate == unlock)
    }

    @Test("Sunrise sky uses a daytime/morning frame rather than restingNight")
    func sunriseSkyUsesMorningHorizon() {
        let model = makeModel(now: at(8, 30, day: 17))
        model.reflectionState.scheduledInterval = nil
        model.state = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 570,
            canRequestExtension: false, lockDate: at(18, 0, day: 17),
            unlockDate: at(7, 0, day: 18)
        )
        let display = DisplayReveal()
        let scene = LockScene()
        let view = RestScreenView(model: model, display: display, scene: scene)
        let fallback = HorizonMoment.restingNight(at: at(8, 30, day: 17)).frame
        model.reflectionState.isDaybreakPresented = true
        let resolved = view.lockFrame(fallback: fallback, at: at(8, 30, day: 17))
        #expect(resolved.sunWeight > 0.5)
        #expect(resolved.moonWeight == 0)
    }
}
