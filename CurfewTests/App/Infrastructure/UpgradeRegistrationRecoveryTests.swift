@testable import Curfew
import CurfewKit
import Foundation
import ServiceManagement
import Testing

@MainActor
struct UpgradeRegistrationRecoveryTests {
    private let start = Date(timeIntervalSince1970: 10000)

    /// A helper whose daemon heartbeat file is fresh, as after a successful restart.
    private func makeHelper(
        service: StubAppService
    ) throws -> (PrivilegedHelperManager, URL) {
        let heartbeat = FileManager.default.temporaryDirectory
            .appendingPathComponent("daemon-alive-\(UUID().uuidString)")
        try Data("alive".utf8).write(to: heartbeat)
        let heartbeatModifiedAt = try #require(
            FileManager.default.attributesOfItem(atPath: heartbeat.path)[.modificationDate]
                as? Date
        )
        let helper = PrivilegedHelperManager(
            daemonService: service,
            loginItemService: StubAppService(status: .notRegistered),
            daemonHeartbeatURL: heartbeat,
            now: { heartbeatModifiedAt },
            daemonRPC: RecoveringDaemonRPC(daemon: service)
        )
        helper.refreshStatus()
        return (helper, heartbeat)
    }

    private func preferences() throws -> (UserDefaults, String) {
        let suite = "UpgradeRecoveryTests.\(UUID().uuidString)"
        return try (#require(UserDefaults(suiteName: suite)), suite)
    }

    /// Observes every five seconds, as an awake Mac does, with a supervisor
    /// that checks in from `version`.
    private func watch(
        _ manager: BackgroundServiceManager, store: SupervisorHealthStore,
        version: String, lockoutActive: Bool = false
    ) async throws {
        manager.refreshSupervisorHealthIfNeeded(at: start)
        for offset in stride(from: 0.0, through: 120, by: 5) {
            let now = start.addingTimeInterval(offset)
            try store.save(SupervisorHealthRecord(lastCheckedAt: now, bundleVersion: version))
            await manager.recoverAfterUpgrade(
                appVersion: "0.0.23", lockoutActive: { lockoutActive }, now: now,
                retryDelay: .zero
            )
        }
    }

    private func manager(
        _ service: StubAppService, _ preferences: UserDefaults,
        store: SupervisorHealthStore = SupervisorHealthStore()
    ) -> BackgroundServiceManager {
        BackgroundServiceManager(
            service: service, preferences: preferences, healthStore: store,
            retireLegacyGuard: {}
        )
    }

    @Test("An outdated supervisor is unregistered and registered again, once")
    func replacesOutdatedSupervisor() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let store = SupervisorHealthStore()
        let manager = manager(service, defaults, store: store)

        try await watch(manager, store: store, version: "0.0.22")

        #expect(service.unregisterCallCount == 1)
        #expect(service.registerCallCount == 1)
        #expect(manager.status == .enabled)
    }

    @Test("A lockout leaves the supervisor registered")
    func lockoutKeepsSupervisor() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let store = SupervisorHealthStore()
        try await watch(
            manager(service, defaults, store: store), store: store, version: "0.0.22",
            lockoutActive: true
        )
        #expect(service.unregisterCallCount == 0)
    }

    @Test("Waking from sleep does not remove a healthy supervisor")
    func sleepIsNotSilence() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let store = SupervisorHealthStore()
        let manager = manager(service, defaults, store: store)
        manager.refreshSupervisorHealthIfNeeded(at: start)
        try store.save(SupervisorHealthRecord(lastCheckedAt: start, bundleVersion: "0.0.23"))
        for offset in [0.0, 5, 4000, 4005] {
            await manager.recoverAfterUpgrade(
                appVersion: "0.0.23", lockoutActive: { false },
                now: start.addingTimeInterval(offset)
            )
        }
        #expect(service.unregisterCallCount == 0)
    }

    @Test("A supervisor registration that fails or is interrupted completes on the next launch")
    func interruptedSupervisorRegistrationCompletes() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(
            status: .enabled, registerResult: .failure(StubServiceError.registerFailed)
        )
        let store = SupervisorHealthStore()
        let manager = manager(service, defaults, store: store)
        try await watch(manager, store: store, version: "0.0.22")
        #expect(manager.lastError != nil)

        // A quit between two retries leaves the ordinary "already tried" mark behind.
        defaults.set(true, forKey: "curfew.backgroundService.registrationAttempted.v1")
        service.registerResult = .success(.enabled)
        let relaunched = self.manager(service, defaults)
        relaunched.ensureRegistered()
        #expect(relaunched.status == .enabled)
    }

    @Test("The uninstall command is refused while a lockout deadline is running")
    func removalRefusedDuringLockout() {
        let record = LockoutDeadlineRecord(
            lockoutStartedAt: start, scheduledUnlockAt: start.addingTimeInterval(600),
            kind: .scheduledTime
        )
        #expect(BackgroundServiceManager.removalRefusal(record, now: start) != nil)
        #expect(BackgroundServiceManager.removalRefusal(
            record, now: start.addingTimeInterval(601)
        ) == nil)
        #expect(BackgroundServiceManager.removalRefusal(nil, now: start) == nil)
    }

    private func observe(
        _ recovery: DaemonUpgradeRecovery, _ helper: PrivilegedHelperManager,
        lockoutActive: @escaping @MainActor () -> Bool = { false }
    ) async {
        for offset in stride(from: 0.0, through: 130, by: 5) {
            await recovery.evaluate(
                helper: helper, appVersion: "0.0.23", lockoutActive: lockoutActive,
                now: start.addingTimeInterval(offset)
            )
        }
    }

    @Test("A daemon that stays unreachable after an upgrade is registered again")
    func replacesUnreachableDaemon() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let (helper, heartbeat) = try makeHelper(service: service)
        defer { try? FileManager.default.removeItem(at: heartbeat) }

        await observe(DaemonUpgradeRecovery(preferences: defaults), helper)

        #expect(service.unregisterCallCount == 1)
        #expect(service.registerCallCount == 1)
        #expect(helper.connectionState == .ready)
    }

    @Test("A lockout leaves the unreachable daemon registered")
    func lockoutKeepsDaemon() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let (helper, heartbeat) = try makeHelper(service: service)
        defer { try? FileManager.default.removeItem(at: heartbeat) }
        await observe(
            DaemonUpgradeRecovery(preferences: defaults), helper, lockoutActive: { true }
        )
        #expect(service.unregisterCallCount == 0)
    }

    @Test("A lockout that begins during the repair stops the removal")
    func lockoutDuringRepairKeepsDaemon() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let (helper, heartbeat) = try makeHelper(service: service)
        defer { try? FileManager.default.removeItem(at: heartbeat) }
        var checks = 0
        let recovery = DaemonUpgradeRecovery(preferences: defaults)
        await observe(recovery, helper) {
            // The first eligible look sees no lockout; the one before removal does.
            checks += 1
            return checks > 25
        }
        #expect(checks > 25)
        #expect(service.unregisterCallCount == 0)

        // An attempt that removed nothing is still owed once the lockout ends.
        await observe(recovery, helper)
        #expect(service.unregisterCallCount == 1)
    }

    @Test("A lost daemon registration stays visible and is retried on the next launch")
    func failedDaemonRegistrationIsReportedAndRetried() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(
            status: .enabled, registerResult: .failure(StubServiceError.registerFailed)
        )
        let (helper, heartbeat) = try makeHelper(service: service)
        defer { try? FileManager.default.removeItem(at: heartbeat) }
        await observe(DaemonUpgradeRecovery(preferences: defaults, retryDelay: .zero), helper)
        #expect(helper.enforcementAvailability == .registrationFailed)
        await helper.heartbeat(lockoutID: UUID())
        await helper.reconcileDaemonStatus()
        #expect(helper.enforcementAvailability == .registrationFailed)

        service.registerResult = .success(.enabled)
        let restored = await DaemonUpgradeRecovery(preferences: defaults).evaluate(
            helper: helper, appVersion: "0.0.23", lockoutActive: { false },
            now: start.addingTimeInterval(300)
        )
        #expect(restored)
        #expect(service.status == .enabled)
    }
}

/// Unreachable until the registration has been replaced, like a daemon running a replaced binary.
private final class RecoveringDaemonRPC: PrivilegedDaemonRPCControlling, @unchecked Sendable {
    private let daemon: StubAppService

    init(daemon: StubAppService) {
        self.daemon = daemon
    }

    func status() async throws -> PrivilegedDaemonStatus {
        guard daemon.registerCallCount > 0, daemon.status == .enabled else {
            throw PrivilegedDaemonRPCError.unavailable
        }
        return PrivilegedDaemonStatus(
            activeRecord: nil, lastHeartbeatAt: nil, shutdownIssued: false
        )
    }

    func armLockout(_: LockoutDeadlineRecord) async throws {}
    func heartbeat(lockoutID _: UUID) async throws {
        _ = try await status()
    }

    func completeLockout(lockoutID _: UUID, reason _: PrivilegedCompletionReason) async throws {}
    func prepareForUninstall() async throws {}
}
