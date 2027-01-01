@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// One morning unlock opens every device: this Mac says when its Sunrise gate
/// is answered or left, and closes it when another device says the same.
@MainActor
struct MorningReleaseTests {
    // MARK: - Another device was unlocked

    @Test("Unlocking another device closes the gate here")
    func remoteUnlockClosesGate() throws {
        let harness = try Harness(now: date(19, 9))
        try #require(harness.model.reflectionState.isDaybreakPresented)

        harness.receive(date(19, 8, 59))

        #expect(!harness.model.reflectionState.isDaybreakPresented)
        #expect(!harness.model.beat.isSunrise)
        #expect(harness.reflections.entries.isEmpty)
    }

    @Test("Closing for another device is not sent back as this Mac's own unlock")
    func remoteUnlockIsNotEchoed() throws {
        let harness = try Harness(now: date(19, 9))
        harness.receive(date(19, 8, 59))
        #expect(harness.transport.published.isEmpty)
    }

    @Test("What the person had typed is saved when another device closes the gate")
    func typedAnswerIsKept() throws {
        let harness = try Harness(now: date(19, 9))
        harness.model.reflectionState.morningDraft.values[JournalPromptIDs.oneThing] =
            .text("Ship it")

        harness.receive(date(19, 8, 59))

        #expect(harness.model.sunriseOneThingToday == "Ship it")
        #expect(harness.transport.published.isEmpty)
    }

    @Test("A phone unlocked before this Mac's curfew ends keeps the gate away afterwards")
    func earlierUnlockKeepsGateAway() throws {
        // Tuesday, because Sunday is a day off and has no night to unlock from.
        let harness = try Harness(now: date(20, 5, 30))
        try #require(harness.model.state.phase == .locked)
        harness.receive(date(20, 5, 29))
        #expect(harness.model.state.phase == .locked, "The night keeps its own end")

        harness.clock.now = date(20, 6, 0)
        harness.model.tick()

        #expect(harness.model.state.phase == .working)
        #expect(!harness.model.reflectionState.isDaybreakPresented)
    }

    @Test("With no unlock anywhere, the gate opens when the night ends")
    func gateOpensWithoutARelease() throws {
        let harness = try Harness(now: date(20, 5, 30))
        try #require(harness.model.state.phase == .locked)

        harness.clock.now = date(20, 6, 0)
        harness.model.tick()

        #expect(harness.model.state.phase == .working)
        #expect(harness.model.reflectionState.isDaybreakPresented)
    }

    @Test("Yesterday's unlock, or one dated ahead, leaves today's gate up")
    func otherTimesDoNotOpen() throws {
        let harness = try Harness(now: date(19, 9))
        harness.receive(date(18, 9))
        harness.receive(date(19, 9, 30))
        #expect(harness.model.reflectionState.isDaybreakPresented)
    }

    @Test("An unlock from before tonight's lock does not open the morning after it")
    func releaseBeforeTheNightDoesNotCount() throws {
        let harness = try Harness(now: date(19, 9))
        harness.model.reflectionState.scheduledInterval = DateInterval(
            start: date(19, 1), end: date(19, 9)
        )
        harness.receive(date(19, 0, 30))
        #expect(harness.model.reflectionState.isDaybreakPresented)
    }

    // MARK: - This Mac was unlocked

    @Test("Answering here tells the other devices once")
    func answeringPublishes() throws {
        let harness = try Harness(now: date(19, 9))
        harness.model.reflectionState.morningDraft.values[JournalPromptIDs.oneThing] =
            .text("Ship it")
        harness.model.advanceSunrise()
        #expect(harness.transport.published.isEmpty)
        harness.model.skipSunrisePage()
        #expect(harness.transport.published == [
            MorningRelease(releasedAt: date(19, 9), kind: .satisfied)
        ])
    }

    @Test("Leaving without an answer opens the other devices too")
    func leavingPublishes() throws {
        let harness = try Harness(now: date(19, 9))
        harness.model.leaveGate()
        #expect(harness.transport.published == [
            MorningRelease(releasedAt: date(19, 9), kind: .override)
        ])
    }

    @Test("Skipping the evening questions opens nothing")
    func eveningPublishesNothing() throws {
        let harness = try Harness(now: date(19, 9))
        harness.model.skipReflection(gate: .evening)
        #expect(harness.transport.published.isEmpty)
    }

    // MARK: - Without internet

    @Test("The local network follows the morning, and macOS never asks behind it")
    func nearbyUnlockFollowsTheMorning() throws {
        let harness = try Harness(now: date(20, 5, 30))
        harness.model.tick()
        let locked = try #require(harness.transport.nearby.last)
        #expect(!locked.schedule.isMorningScreenUp)
        #expect(!locked.mayAskForAccess)

        harness.clock.now = date(20, 6, 0)
        harness.model.tick()
        harness.clock.now = date(20, 6, 1)
        harness.model.tick()
        let morning = try #require(harness.transport.nearby.last)
        #expect(morning.schedule == NearbyUnlockSchedule(
            morningStartedAt: date(20, 6), isMorningScreenUp: true
        ))
        #expect(!morning.mayAskForAccess)

        harness.model.leaveGate()
        harness.model.tick()
        let open = try #require(harness.transport.nearby.last)
        #expect(!open.schedule.isMorningScreenUp)
        #expect(open.mayAskForAccess)
    }

    // MARK: - Fixtures

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        SunriseGateTests.localDate(day, hour, minute)
    }

    @MainActor
    private final class Clock {
        var now: Date
        init(_ now: Date) {
            self.now = now
        }
    }

    @MainActor
    private struct Harness {
        let model: CurfewAppModel
        let clock: Clock
        let reflections = MemoryReflections()
        let transport = MorningReleaseTransport()

        init(now: Date) throws {
            let clock = Clock(now)
            let suite = "MorningReleaseTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let store = CurfewSettingsStore(defaults: defaults)
            let enrollment = AccountDeviceEnrollment(
                deviceID: UUID(), keyEpoch: 1, enrolledAt: now
            )
            var settings = CurfewSettings.default
            settings.schedule = .tenToSix
            settings.hasCompletedInitialSetup = true
            settings.accountSync = AccountSyncConfiguration(
                enrollment: enrollment, releasePolicy: nil
            )
            store.save(settings)
            store.saveAutomaticScheduleConsent(true)
            let engine = AccountSyncEngine(transport: transport)
            self.clock = clock
            self.model = CurfewAppModel(
                settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
                featureFlags: FeatureFlags(
                    widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                    privilegedHelperEnabled: false, calendarEnabled: false
                ),
                activityRecorder: NullActivityRecording(),
                reflectionState: ReflectionRuntimeState(recorder: reflections),
                licenseGate: LicenseGate(defaults: defaults),
                accountSyncEngine: engine,
                lockoutDeadlineStore: .ephemeralForTesting(),
                accountWakeLedgerStore: AccountWakeLedgerStore(
                    recordURL: FileManager.default.temporaryDirectory
                        .appendingPathComponent("morning-release-\(UUID()).json")
                ),
                runtimeNow: now,
                enforcementClock: { clock.now }
            )
            engine.start(enrollment: enrollment)
        }

        func receive(_ releasedAt: Date) {
            transport.callbacks?.onMorningReleases([
                MorningRelease(releasedAt: releasedAt, kind: .satisfied)
            ])
        }
    }
}

@MainActor
private final class MorningReleaseTransport: AccountSyncTransporting {
    private(set) var callbacks: AccountSyncTransportCallbacks?
    private(set) var published: [MorningRelease] = []
    private(set) var nearby: [(schedule: NearbyUnlockSchedule, mayAskForAccess: Bool)] = []

    func connect(deviceID _: UUID, callbacks: AccountSyncTransportCallbacks) {
        self.callbacks = callbacks
    }

    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}

    func publishMorningRelease(
        _ release: MorningRelease, enrollment _: AccountDeviceEnrollment
    ) {
        published.append(release)
    }

    func updateNearbyUnlock(
        _ schedule: NearbyUnlockSchedule, mayAskForAccess: Bool, deviceID _: UUID
    ) -> Bool {
        nearby.append((schedule, mayAskForAccess))
        return false
    }

    func disconnect() {}
}
