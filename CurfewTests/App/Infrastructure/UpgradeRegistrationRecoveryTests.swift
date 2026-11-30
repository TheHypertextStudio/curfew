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
        let helper = PrivilegedHelperManager(
            daemonService: service,
            loginItemService: StubAppService(status: .notRegistered),
            daemonHeartbeatURL: heartbeat,
            daemonRPC: RecoveringDaemonRPC(daemon: service)
        )
        helper.refreshStatus()
        return (helper, heartbeat)
    }

    private func preferences() throws -> (UserDefaults, String) {
        let suite = "UpgradeRecoveryTests.\(UUID().uuidString)"
        return try (#require(UserDefaults(suiteName: suite)), suite)
    }

    @Test("An outdated supervisor is unregistered and registered again, once")
    func replacesOutdatedSupervisor() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let store = SupervisorHealthStore()
        let manager = BackgroundServiceManager(
            service: service, preferences: defaults, healthStore: store,
            retireLegacyGuard: {}
        )
        manager.refreshSupervisorHealthIfNeeded(at: start)
        let later = start.addingTimeInterval(200)
        try store.save(SupervisorHealthRecord(lastCheckedAt: later, bundleVersion: "0.0.22"))

        await manager.recoverAfterUpgrade(appVersion: "0.0.23", lockoutActive: false, now: later)
        await manager.recoverAfterUpgrade(appVersion: "0.0.23", lockoutActive: false, now: later)

        #expect(service.unregisterCallCount == 1)
        #expect(service.registerCallCount == 1)
        #expect(manager.status == .enabled)
    }

    @Test("A failed supervisor registration is retried on the next launch")
    func failedSupervisorRegistrationRetries() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(
            status: .enabled, registerResult: .failure(StubServiceError.registerFailed)
        )
        let manager = BackgroundServiceManager(
            service: service, preferences: defaults, healthStore: SupervisorHealthStore(),
            retireLegacyGuard: {}
        )
        manager.refreshSupervisorHealthIfNeeded(at: start)
        await manager.recoverAfterUpgrade(
            appVersion: "0.0.23", lockoutActive: false, now: start.addingTimeInterval(200),
            retryDelay: .zero
        )
        #expect(manager.lastError != nil)

        service.registerResult = .success(.enabled)
        let relaunched = BackgroundServiceManager(
            service: service, preferences: defaults, healthStore: SupervisorHealthStore(),
            retireLegacyGuard: {}
        )
        relaunched.ensureRegistered()
        #expect(relaunched.status == .enabled)
    }

    @Test("A daemon that stays unreachable after an upgrade is registered again")
    func replacesUnreachableDaemon() async throws {
        let (defaults, suite) = try preferences()
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = StubAppService(status: .enabled)
        let (helper, heartbeat) = try makeHelper(service: service)
        defer { try? FileManager.default.removeItem(at: heartbeat) }
        let recovery = DaemonUpgradeRecovery(preferences: defaults)

        await recovery.evaluate(
            helper: helper, appVersion: "0.0.23", lockoutActive: false, now: start
        )
        #expect(service.unregisterCallCount == 0)
        await recovery.evaluate(
            helper: helper, appVersion: "0.0.23", lockoutActive: false,
            now: start.addingTimeInterval(130)
        )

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
        let recovery = DaemonUpgradeRecovery(preferences: defaults)
        for offset in [0.0, 600] {
            await recovery.evaluate(
                helper: helper, appVersion: "0.0.23", lockoutActive: true,
                now: start.addingTimeInterval(offset)
            )
        }
        #expect(service.unregisterCallCount == 0)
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
        let recovery = DaemonUpgradeRecovery(preferences: defaults, retryDelay: .zero)
        for offset in [0.0, 130] {
            await recovery.evaluate(
                helper: helper, appVersion: "0.0.23", lockoutActive: false,
                now: start.addingTimeInterval(offset)
            )
        }
        #expect(helper.enforcementAvailability == .registrationFailed)

        service.registerResult = .success(.enabled)
        let restored = await DaemonUpgradeRecovery(preferences: defaults).evaluate(
            helper: helper, appVersion: "0.0.23", lockoutActive: false,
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
    func heartbeat(lockoutID _: UUID) async throws {}
    func completeLockout(lockoutID _: UUID, reason _: PrivilegedCompletionReason) async throws {}
    func prepareForUninstall() async throws {}
}
