@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Today actions that `curfew-ctl` files in the inbox run through the same
/// model methods as Today's buttons.
@MainActor
struct TodayActionAdoptionTests {
    private let calendar = Calendar.current

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 16, hour: hour, minute: minute
        ))!
    }

    private struct Fixture {
        let directory: URL
        let model: CurfewAppModel
        let inbox: TodayActionInbox
        let activity: ActivityStore
    }

    private func withArmedModel(
        at clock: Date,
        weeklyExtensions: Int = 3,
        _ body: (Fixture) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-actions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = try #require(UserDefaults(suiteName: "TodayActions.\(UUID().uuidString)"))
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = store.load()
        settings.hasCompletedInitialSetup = true
        settings.autoShutdownEnabled = false
        settings.extensionWeeklyLimit = weeklyExtensions
        for day in Weekday.allCases {
            settings.schedule.rules[day] = DayRule(
                isDayOff: false, lockMinutes: 18 * 60, unlockMinutes: 7 * 60
            )
        }
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)
        let activity = try ActivityTestSupport.makeEphemeralStore(label: "today-actions")
        let coordinator = ExternalPreferencesCoordinator(
            fileURL: directory.appendingPathComponent("external-preferences.stamp")
        )
        let model = CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: ActivityRecorder(store: activity),
            lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore(),
            keyboardShield: KeyboardShieldSpy(),
            runtimeStateStore: EnforcementRuntimeStateStore(
                recordURL: directory.appendingPathComponent("runtime.json")
            ),
            runtimeNow: clock, enforcementClock: { clock },
            externalPreferencesCoordinator: coordinator
        )
        defer { model.stopEnforcementForUninstall() }
        model.reflectionState.recorder = InMemoryReflectionRecording()
        model.start()
        try await body(Fixture(
            directory: directory, model: model,
            inbox: TodayActionInbox(directory: directory), activity: activity
        ))
    }

    @Test("A terminal lock calls it a day exactly as Today's button does")
    func lockCallsItADay() async throws {
        try await withArmedModel(at: at(17, 10)) { fixture in
            #expect(fixture.model.state.phase == .working)
            let request = try fixture.inbox.submit(.lock, at: at(17, 10))

            fixture.model.applyTodayActionRequests()

            #expect(fixture.model.state.phase == .locked)
            let answer = try #require(try fixture.inbox.request(id: request.id))
            #expect(answer.outcome == .applied)
            #expect(answer.claimedAt != nil)
            let ends = try fixture.activity.events(in: .distantPast ... .distantFuture)
                .compactMap(DayEnding.init(event:))
            #expect(ends.map(\.cause) == [.calledItADay])
        }
    }

    @Test("A terminal lock outside the working day is refused with a reason")
    func lockRefused() async throws {
        try await withArmedModel(at: at(19)) { fixture in
            #expect(fixture.model.state.phase == .locked)
            let request = try fixture.inbox.submit(.lock, at: at(19))
            fixture.model.applyTodayActionRequests()
            let answer = try #require(try fixture.inbox.request(id: request.id))
            #expect(answer.outcome == .refused)
            #expect(answer.detail?.isEmpty == false)
        }
    }

    @Test("Terminal more time spends this week's extensions and stops when they run out")
    func moreTime() async throws {
        try await withArmedModel(at: at(17, 50), weeklyExtensions: 1) { fixture in
            #expect(fixture.model.state.canRequestExtension)
            let first = try fixture.inbox.submit(.moreTime, at: at(17, 50))
            fixture.model.applyTodayActionRequests()
            #expect(try fixture.inbox.request(id: first.id)?.outcome == .applied)
            #expect(fixture.model.extensionsRemaining == 0)

            let second = try fixture.inbox.submit(.moreTime, at: at(17, 50))
            fixture.model.applyTodayActionRequests()
            #expect(try fixture.inbox.request(id: second.id)?.outcome == .refused)
        }
    }

    @Test("The one thing named and ticked from a terminal shows on Today")
    func oneThing() async throws {
        try await withArmedModel(at: at(10)) { fixture in
            try fixture.inbox.submit(.setOneThing("Ship billing"), at: at(10))
            fixture.model.applyTodayActionRequests()
            #expect(fixture.model.todaysOneThing == TodayOneThing(
                text: "Ship billing",
                isDone: false
            ))

            try fixture.inbox.submit(.markOneThing(done: true), at: at(10))
            fixture.model.applyTodayActionRequests()
            #expect(fixture.model.todaysOneThing?.isDone == true)
        }
    }

    @Test("A request older than the inbox's limit never runs")
    func staleRequest() async throws {
        try await withArmedModel(at: at(17, 10)) { fixture in
            try fixture.inbox.submit(.lock, at: at(17, 9))
            fixture.model.applyTodayActionRequests()
            #expect(fixture.model.state.phase == .working)
        }
    }

    @Test("A request the terminal withdrew never runs")
    func withdrawnRequest() async throws {
        try await withArmedModel(at: at(17, 10)) { fixture in
            let request = try fixture.inbox.submit(.lock, at: at(17, 10))
            #expect(try fixture.inbox.withdraw(id: request.id) == nil)
            fixture.model.applyTodayActionRequests()
            #expect(fixture.model.state.phase == .working)
        }
    }

    @Test("A stamp from curfew-ctl makes the app answer the inbox on its own")
    func stampWiring() async throws {
        try await withArmedModel(at: at(17, 10)) { fixture in
            let request = try fixture.inbox.submit(.lock, at: at(17, 10))
            try fixture.model.externalPreferencesCoordinator.markChanged()
            fixture.model.adoptExternalPreferencesIfNeeded()
            for _ in 0 ..< 50 where try fixture.inbox.request(id: request.id)?.outcome == nil {
                await Task.yield()
            }
            #expect(try fixture.inbox.request(id: request.id)?.outcome == .applied)
            #expect(fixture.model.state.phase == .locked)
        }
    }
}
