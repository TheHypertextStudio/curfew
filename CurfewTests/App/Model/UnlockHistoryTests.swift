@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Which early unlocks this Mac sends, keeps and shows.
@MainActor
struct UnlockHistoryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Confirming an override here sends it at once")
    func localOverrideIsSent() throws {
        let harness = try Harness(now: now)
        let event = event("The deploy is failing.", at: now)
        harness.model.recordOverrideEvent(event)
        #expect(harness.transport.published == [[EarlyUnlock(event)]])
        #expect(harness.stored.isEmpty, "The override log already has it")
    }

    @Test("Older overrides are copied to the account, and never twice")
    func historyIsCopiedOnce() throws {
        let old = [event("First.", at: now - 90000), event("Second.", at: now - 80000)]
        let harness = try Harness(now: now, overrides: old)
        let unlocks = old.map(EarlyUnlock.init)

        harness.receive([], holding: [])
        #expect(harness.transport.published == [unlocks])

        // The account now has the first one, and sends it back.
        harness.receive([unlocks[0]], holding: [unlocks[0].id])
        #expect(harness.transport.published.last == [unlocks[1]])
        harness.receive(unlocks, holding: Set(unlocks.map(\.id)))
        #expect(harness.transport.published.count == 2)
        #expect(harness.stored.isEmpty, "This Mac's own overrides are not shown a second time")
    }

    @Test("Another device's unlock is kept once and not sent back")
    func otherDevicesUnlock() throws {
        let harness = try Harness(now: now)
        let phone = unlock(at: now - 60)
        harness.receive([phone], holding: [phone.id])
        harness.receive([phone], holding: [phone.id])
        harness.receive([], holding: [])
        #expect(harness.stored == [phone])
        #expect(harness.transport.published.isEmpty)
    }

    @Test("An unlock older than the history this Mac keeps is left out")
    func expiredUnlock() throws {
        let harness = try Harness(now: now)
        let old = unlock(at: now - CurfewAppModel.activityRetentionSeconds - 1)
        harness.receive([old], holding: [old.id])
        #expect(harness.stored.isEmpty)
    }

    @Test("A remote unlock is recorded once, and sent until the account has it")
    func remoteUnlock() throws {
        let harness = try Harness(now: now)
        let remote = remoteOverride(targets: [harness.deviceID, UUID()])
        harness.model.acceptAccountRemoteOverride(remote)
        harness.model.acceptAccountRemoteOverride(remote)
        #expect(harness.stored.map(\.id) == [remote.overrideID])
        #expect(harness.transport.published.count == 1)

        harness.receive([], holding: [])
        #expect(harness.transport.published.count == 2)
        harness.receive(harness.stored, holding: [remote.overrideID])
        #expect(harness.transport.published.count == 2)
        #expect(harness.stored.count == 1)
    }

    @Test("A remote unlock that names another device first is left for that device")
    func remoteUnlockOfTwoDevices() throws {
        let harness = try Harness(now: now)
        harness.model.acceptAccountRemoteOverride(
            remoteOverride(targets: [UUID(), harness.deviceID])
        )
        #expect(harness.model.accountRemoteOverride != nil)
        #expect(harness.stored.isEmpty)
        #expect(harness.transport.published.isEmpty)
    }

    @Test("The reason field stops at the longest reason the history accepts")
    func reasonFieldStops() throws {
        let harness = try Harness(now: now)
        harness.model.overrideReasonDraft = String(repeating: "a", count: 501)
        harness.model.limitOverrideReasonDraft()
        #expect(harness.model.overrideReasonDraft.count == 500)
    }

    @Test("Kept unlocks survive a relaunch, still marked for sending, in a private file")
    func storeSurvivesRelaunch() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("unlocks-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let made = unlock(at: now)
        let received = unlock(at: now - 60)
        let store = SyncedUnlockStore(url: url)
        #expect(store.record(made))
        store.merge([received, made], keepingSince: .distantPast)

        let reopened = SyncedUnlockStore(url: url)
        #expect(reopened.unlocks == [received, made])
        #expect(reopened.recordedHere == [made])
        #expect(!reopened.record(made))
        // The command-line tool and assistants read the same file.
        let read = try SyncedUnlockLog.unlocks(in: now - 60 ... now, at: url)
        #expect(read.map(\.startsAt) == [received.startsAt, made.startsAt])
        #expect(read.map(\.origin) == [.anotherDevice, .thisMac])
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]
        #expect(mode as? Int == 0o600)
    }

    // MARK: - Fixtures

    private func event(_ reason: String, at date: Date) -> OverrideEvent {
        OverrideEvent(
            timestamp: date, deviceName: "Mac", reason: reason, grantedDurationMinutes: 30
        )
    }

    private func unlock(at date: Date) -> EarlyUnlock {
        EarlyUnlock(id: UUID(), kind: .alarm, reason: "Already up.", startsAt: date)
    }

    private func remoteOverride(targets: [UUID]) -> AccountRemoteOverride {
        AccountRemoteOverride(
            overrideID: UUID(), requestID: UUID(), targetDeviceIDs: targets,
            reason: "Asked for from Claude.", durationMinutes: 15, startsAt: now,
            authorizedBy: .mcpUserApproval, status: .active
        )
    }

    @MainActor
    private struct Harness {
        let model: CurfewAppModel
        let deviceID = UUID()
        let transport = UnlockTransport()

        init(now: Date, overrides: [OverrideEvent] = []) throws {
            let suite = "UnlockHistoryTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let store = CurfewSettingsStore(defaults: defaults)
            let enrollment = AccountDeviceEnrollment(
                deviceID: deviceID, keyEpoch: 1, enrolledAt: now
            )
            var settings = CurfewSettings.default
            settings.hasCompletedInitialSetup = true
            settings.accountSync = AccountSyncConfiguration(
                enrollment: enrollment, releasePolicy: nil
            )
            store.save(settings)
            for event in overrides {
                store.appendOverrideEvent(event)
            }
            let engine = AccountSyncEngine(transport: transport)
            self.model = CurfewAppModel(
                settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
                activityRecorder: NullActivityRecording(),
                reflectionState: ReflectionRuntimeState(),
                accountSyncEngine: engine,
                lockoutDeadlineStore: .ephemeralForTesting(),
                enforcementClock: { now }
            )
            model.currentTime = now
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(suite, isDirectory: true)
            model.remoteOverrideReleaseStore = BreakGlassStore(
                recordURL: directory.appendingPathComponent("release.json"),
                secretURL: directory.appendingPathComponent("secret")
            )
            engine.start(enrollment: enrollment)
        }

        var stored: [EarlyUnlock] {
            model.reflectionState.syncedUnlocks.unlocks
        }

        func receive(_ unlocks: [EarlyUnlock], holding recordIDs: Set<UUID>) {
            transport.callbacks?.onUnlockSnapshot(
                AccountUnlockSnapshot(unlocks: unlocks, recordIDs: recordIDs)
            )
        }
    }
}

@MainActor
private final class UnlockTransport: AccountSyncTransporting {
    private(set) var callbacks: AccountSyncTransportCallbacks?
    private(set) var published: [[EarlyUnlock]] = []

    func connect(deviceID _: UUID, callbacks: AccountSyncTransportCallbacks) {
        self.callbacks = callbacks
    }

    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}

    func publishUnlocks(_ unlocks: [EarlyUnlock], enrollment _: AccountDeviceEnrollment) {
        published.append(unlocks)
    }

    func disconnect() {}
}
