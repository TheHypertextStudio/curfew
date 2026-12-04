@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct TickPerformanceTests {
    @Test("ShutdownWorkflow skips protected-work context before the fire deadline")
    func shutdownWorkflowSkipsProtectedWorkBeforeDeadline() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let spy = ShutdownControllerSpy(results: [])
        var workflow = ShutdownWorkflow()

        #expect(!workflow.needsProtectedWorkContext(at: now))

        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy
        )
        #expect(!workflow.needsProtectedWorkContext(at: now.addingTimeInterval(60)))
        #expect(workflow.needsProtectedWorkContext(at: now.addingTimeInterval(10 * 60)))

        workflow.update(
            now: now.addingTimeInterval(10 * 60),
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: spy,
            context: ProtectedWorkContext(policy: .default, hasActiveWork: true)
        )
        #expect(workflow.needsProtectedWorkContext(at: now.addingTimeInterval(10 * 60 + 1)))
    }

    @Test("Time-mode ticks skip SQLite activity queries and hours-mode ticks reuse unchanged cache")
    func activityQueriesAreSkippedOrCachedPerTick() {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = CurfewSettingsStore(defaults: defaults)
        var timeSchedule = WeeklySchedule.standardNineToFive
        for weekday in Weekday.allCases {
            timeSchedule.rules[weekday] = DayRule(
                isDayOff: false,
                lockMinutes: 23 * 60,
                unlockMinutes: 0,
                mode: .time
            )
        }
        var settings = CurfewSettings.default
        settings.schedule = timeSchedule
        settings.hasCompletedInitialSetup = true
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)

        let spy = CountingActivityRecorder()
        // An empty activity log counts every minute since midnight as worked, so
        // an hours-mode day is already locked by mid-morning. Locking performs
        // its own query, which this test must not count.
        let now = Calendar.current
            .date(bySettingHour: 6, minute: 0, second: 0, of: Date()) ?? Date()
        let model = CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: spy,
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            runtimeNow: now,
            enforcementClock: { now }
        )

        let baseline = spy.eventsCallCount

        model.tick()
        model.tick()
        model.tick()
        #expect(spy.eventsCallCount == baseline)

        var hoursSchedule = WeeklySchedule.standardNineToFive
        for weekday in Weekday.allCases {
            hoursSchedule.rules[weekday] = DayRule(
                isDayOff: false,
                lockMinutes: 23 * 60,
                unlockMinutes: 0,
                mode: .hours,
                hoursLimitMinutes: 8 * 60
            )
        }
        model.settings.schedule = hoursSchedule

        model.tick()
        model.tick()
        model.tick()
        #expect(spy.eventsCallCount == baseline + 1)

        spy.recordExtensionGranted(minutes: 15, at: model.currentTime)
        model.tick()
        #expect(spy.eventsCallCount == baseline + 2)
    }

    @Test("Weekly reflections query memoizes by week and mutationCount")
    func weeklyReflectionsMemoizeByWeekAndMutationCount() {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }

        let recorder = CountingReflectionRecorder()
        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            reflectionState: ReflectionRuntimeState(recorder: recorder),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true)
        )
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        // Model initialization runs `seedReflectionGatesResolvedToday()` once;
        // assert deltas relative to that baseline.
        let baseline = recorder.fetchCount

        _ = model.reflections(inWeekOf: day)
        _ = model.reflections(inWeekOf: day.addingTimeInterval(60))
        #expect(recorder.fetchCount == baseline + 1)

        recorder.record(Reflection(timestamp: day, gate: .morning, answers: []))
        _ = model.reflections(inWeekOf: day.addingTimeInterval(120))
        #expect(recorder.fetchCount == baseline + 2)
    }

    @Test("menuBarHeaderLine reads statusLine without building full snapshot")
    func menuBarHeaderLineMatchesStatusLineWhenLocked() {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true)
        )
        model.completeOnboardingFlow(choice: .remoteControlsOnly)
        model.state = CurfewEvaluation(
            phase: .locked,
            warningStage: .lockout,
            minutesRemaining: 0,
            canRequestExtension: false,
            lockDate: nil,
            unlockDate: nil
        )
        #expect(model.menuBarHeaderLine == model.statusLine)
    }
}

@MainActor
private final class CountingActivityRecorder: ActivityRecording {
    private(set) var eventsCallCount = 0
    private(set) var mutationCount = 0

    func recordPhaseTransition(
        from previous: EnforcementPhase,
        to current: EnforcementPhase,
        at timestamp: Date
    ) {}

    func recordExtensionGranted(minutes: Int, at timestamp: Date) {
        mutationCount &+= 1
    }

    func recordOverrideGranted(minutes: Int, reason: String, at timestamp: Date) {
        mutationCount &+= 1
    }

    func recordWarningEscalation(
        stageDescriptor: String,
        minutesRemaining: Int,
        at timestamp: Date
    ) {}

    func events(in range: ClosedRange<Date>) -> [ActivityEvent] {
        eventsCallCount += 1
        return []
    }

    func exportCSV(in range: ClosedRange<Date>) throws -> String {
        ""
    }

    func trim(olderThan seconds: TimeInterval, now: Date) {}
}

@MainActor
private final class CountingReflectionRecorder: ReflectionRecording {
    private(set) var fetchCount = 0
    private(set) var mutationCount = 0
    private var stored: [Reflection] = []

    func record(_ reflection: Reflection) {
        stored.append(reflection)
        mutationCount &+= 1
    }

    func reflections(in range: ClosedRange<Date>) -> [Reflection] {
        fetchCount += 1
        return stored.filter { range.contains($0.timestamp) }
    }

    func trim(olderThan seconds: TimeInterval, now: Date) {}
}
