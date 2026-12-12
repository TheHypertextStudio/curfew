@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Setting the system clock ahead must not end a schedule or limit wait.
@MainActor
struct WallClockCompensationTests {
    private final class FakeClock {
        // Noon on a weekday, outside any lockout that would hold a looser change.
        var wall = Date(timeIntervalSince1970: 1_800_043_200)
        var elapsed: TimeInterval = 1000
        var boot = "boot-a"
    }

    private func makeModel(clock: FakeClock, defaults: UserDefaults) -> CurfewAppModel {
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        var proposed = settings.schedule
        var monday = proposed.rule(for: .monday)
        monday.lockMinutes += 60
        proposed.rules[.monday] = monday
        settings.pendingScheduleChange = PendingScheduleChange(
            proposedSchedule: proposed, requestedAt: clock.wall,
            effectiveAt: clock.wall.addingTimeInterval(86400), classification: .weaker
        )
        settings.pendingLimitChanges = [PendingLimitChange(
            limit: .overrideCount, value: settings.overrideWeeklyLimit + 1,
            requestedAt: clock.wall, effectiveAt: clock.wall.addingTimeInterval(86400)
        )]
        store.save(settings)
        return CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: LockoutDeadlineStore(
                recordURL: FileManager.default
                    .temporaryDirectory.appendingPathComponent("curfew-clock-\(UUID()).json")
            ),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            enforcementClock: { clock.wall },
            wallClockSource: WallClockSource(
                bootSession: { clock.boot }, elapsedSeconds: { clock.elapsed }
            )
        )
    }

    private func freshDefaults() -> UserDefaults {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test("A clock set two days ahead leaves both waits a day away")
    func clockSetAheadKeepsTheWait() throws {
        let clock = FakeClock()
        let start = clock.wall
        let model = makeModel(clock: clock, defaults: freshDefaults())
        model.refreshDisplayState()

        clock.wall = start.addingTimeInterval(2 * 86400 + 1)
        clock.elapsed += 1
        model.refreshDisplayState()

        let pending = try #require(model.settings.pendingScheduleChange)
        #expect(pending.effectiveAt == start.addingTimeInterval(3 * 86400))
        #expect(model.settings.pendingLimitChanges.first?.effectiveAt ==
            start.addingTimeInterval(3 * 86400))
    }

    @Test("A wait still ends once its real time has passed")
    func realTimeStillApplies() {
        let clock = FakeClock()
        let start = clock.wall
        let model = makeModel(clock: clock, defaults: freshDefaults())
        model.refreshDisplayState()

        clock.wall = start.addingTimeInterval(86401)
        clock.elapsed += 86401
        model.refreshDisplayState()

        #expect(model.settings.pendingScheduleChange == nil)
    }

    @Test("A relaunch in the same boot still notices a clock moved while closed")
    func relaunchStillNotices() throws {
        let clock = FakeClock()
        let start = clock.wall
        let defaults = freshDefaults()
        makeModel(clock: clock, defaults: defaults).refreshDisplayState()

        clock.wall = start.addingTimeInterval(2 * 86400)
        clock.elapsed += 60
        let relaunched = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            enforcementClock: { clock.wall },
            wallClockSource: WallClockSource(
                bootSession: { clock.boot }, elapsedSeconds: { clock.elapsed }
            )
        )
        relaunched.refreshDisplayState()

        let pending = try #require(relaunched.settings.pendingScheduleChange)
        #expect(pending.effectiveAt == start.addingTimeInterval(3 * 86400 - 60))
    }
}
