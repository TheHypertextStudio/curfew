@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Every change the app makes reaches the widget through the tick, so no
/// feature has to remember to reload it. Models here never show a window:
/// overlays are suppressed in the test host, the keyboard shield is a spy and
/// the Curfew helper is disabled.
@MainActor
struct WidgetMirrorWiringTests {
    private let calendar = Calendar.current

    /// Monday 16 November 2026 unless `day` says otherwise.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 16) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 11, day: day, hour: hour, minute: minute
        ))!
    }

    private final class Clock {
        var now: Date
        init(_ now: Date) {
            self.now = now
        }
    }

    private static func store(consent: Bool = true) -> CurfewSettingsStore {
        let defaults = UserDefaults(suiteName: "WidgetMirrorWiringTests.\(UUID().uuidString)")!
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = store.load()
        settings.hasCompletedInitialSetup = true
        settings.autoShutdownEnabled = false
        settings.extensionWeeklyLimit = 3
        settings.extensionDurationMinutes = 15
        settings.overrideWeeklyLimit = 2
        settings.overrideDurationMinutes = 30
        for day in Weekday.allCases {
            settings.schedule.rules[day] = DayRule(
                isDayOff: false, lockMinutes: 18 * 60, unlockMinutes: 7 * 60
            )
        }
        store.save(settings)
        store.saveAutomaticScheduleConsent(consent)
        return store
    }

    private func model(
        _ clock: Clock,
        sink: RecordingWidgetMirrorSink,
        store: CurfewSettingsStore? = nil
    ) -> CurfewAppModel {
        CurfewAppModel(
            settingsStore: store ?? Self.store(), appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: true, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            keyboardShield: KeyboardShieldSpy(),
            runtimeNow: clock.now, enforcementClock: { clock.now },
            widgetMirrorSink: sink
        )
    }

    @Test("An extension, the lock and an override each reload the widget once")
    func grantsReloadTheWidget() throws {
        let clock = Clock(at(17, 50))
        let sink = RecordingWidgetMirrorSink()
        let model = model(clock, sink: sink)
        defer { model.stopEnforcementForUninstall() }
        model.start()
        let first = sink.reloads
        #expect(first >= 1)
        #expect(try #require(sink.snapshots.last).deadline == at(18))

        model.tick()
        clock.now = at(17, 50).addingTimeInterval(30)
        model.tick()
        #expect(sink.reloads == first)

        try #require(model.state.canRequestExtension)
        model.confirmExtensionRequest()
        #expect(sink.reloads == first + 1)
        #expect(try #require(sink.snapshots.last).deadline == at(18, 15))

        clock.now = at(18, 15)
        model.tick()
        #expect(model.state.phase == .locked)
        #expect(sink.reloads == first + 2)
        #expect(try #require(sink.snapshots.last).phase == "locked")

        model.beginOverrideRequest()
        model.overrideReasonDraft = String(repeating: "a", count: 60)
        clock.now = at(18, 21)
        model.tick()
        let beforeOverride = sink.reloads
        model.confirmOverride()
        #expect(sink.reloads == beforeOverride + 1)
        let snapshot = try #require(sink.snapshots.last)
        #expect(snapshot.phase != "locked")
        #expect(snapshot.deadline == at(18, 51))
    }

    @Test("A schedule edit reloads the widget with the new schedule")
    func scheduleEditReloads() throws {
        let clock = Clock(at(12))
        let sink = RecordingWidgetMirrorSink()
        let model = model(clock, sink: sink)
        model.displayTick()
        let before = sink.reloads
        var schedule = model.settings.schedule
        for day in Weekday.allCases {
            schedule.rules[day] = DayRule(
                isDayOff: false,
                lockMinutes: 17 * 60,
                unlockMinutes: 7 * 60
            )
        }
        model.settings.schedule = schedule
        model.displayTick()
        #expect(sink.reloads == before + 1)
        #expect(try #require(sink.settings.last).schedule == schedule)
    }

    @Test("A settings change the widget does not draw leaves it alone")
    func unrelatedSettingsDoNotReload() {
        let clock = Clock(at(12))
        let sink = RecordingWidgetMirrorSink()
        let model = model(clock, sink: sink)
        model.displayTick()
        let before = sink.reloads
        model.requestLimit(.extensionCount, value: 1)
        model.settings.autoShutdownEnabled = true
        model.displayTick()
        #expect(sink.reloads == before)
    }

    @Test("Launch publishes to the widget once when enforcement starts")
    func launchPublishesOnce() {
        let clock = Clock(at(12))
        let sink = RecordingWidgetMirrorSink()
        let model = model(clock, sink: sink)
        defer { model.stopEnforcementForUninstall() }
        AppCoordinator().handleInitialLaunch(model: model, shouldStartEnforcement: true)
        #expect(sink.reloads == 1)
    }

    @Test("With the weekly schedule off the widget is told there is no curfew")
    func scheduleOffMirrorsNoCurfew() throws {
        let clock = Clock(at(12))
        let sink = RecordingWidgetMirrorSink()
        let model = model(clock, sink: sink, store: Self.store(consent: false))
        model.displayTick()
        let mirrored = try #require(sink.settings.last)
        #expect(mirrored.schedule == .allDaysOff)
    }
}
