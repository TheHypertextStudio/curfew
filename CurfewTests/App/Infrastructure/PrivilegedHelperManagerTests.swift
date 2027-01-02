@testable import Curfew
@testable import CurfewKit
import Foundation
import ServiceManagement
import Testing

@MainActor
struct PrivilegedHelperManagerTests {
    @Test("An enabled helper is ready only while its daemon heartbeat is fresh")
    func daemonReadinessRequiresFreshHeartbeat() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-helper-heartbeat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let heartbeat = root.appendingPathComponent(".daemon-alive")
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonHeartbeatURL: heartbeat,
            now: { now }
        )
        manager.refreshStatus()
        #expect(!manager.isDaemonResponding)

        try Data("alive".utf8).write(to: heartbeat)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-15)],
            ofItemAtPath: heartbeat.path
        )
        #expect(manager.isDaemonResponding)

        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-90)],
            ofItemAtPath: heartbeat.path
        )
        #expect(!manager.isDaemonResponding)
    }

    @Test("Curfew Dev does not claim remote-lock readiness while personal Curfew owns enforcement")
    func studioRemoteReadinessRespectsHigherPriorityOwner() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-studio-owner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let heartbeat = root.appendingPathComponent(".daemon-alive")
        try Data("alive".utf8).write(to: heartbeat)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-15)],
            ofItemAtPath: heartbeat.path
        )
        let personalOwner = EnforcementOwner(
            flavor: CurfewFlavor.production.rawValue,
            bundleIdentifier: SharedPaths.defaultsSuiteName(for: .production),
            displayName: "Curfew",
            processIdentifier: 42,
            acquiredAt: now
        )
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonHeartbeatURL: heartbeat,
            now: { now },
            flavor: .development,
            liveEnforcementOwner: { personalOwner }
        )
        manager.refreshStatus()

        #expect(manager.isDaemonResponding)
        #expect(!manager.isRemoteLockEnforcementAvailable)
    }

    @Test("refreshStatus mirrors daemon and login item statuses")
    func refreshStatusMirrorsServices() {
        let daemon = StubAppService(status: .requiresApproval)
        let loginItem = StubAppService(status: .enabled)
        let manager = PrivilegedHelperManager(
            daemonService: daemon,
            loginItemService: loginItem
        )

        manager.refreshStatus()

        #expect(manager.daemonStatus == SMAppService.Status.requiresApproval)
        #expect(manager.loginItemStatus == SMAppService.Status.enabled)
    }

    @Test("installDaemon registers the daemon service and clears prior error state")
    func installDaemonRegisters() {
        let daemon = StubAppService(status: .notRegistered, registerResult: .success(.enabled))
        let manager = PrivilegedHelperManager(
            daemonService: daemon,
            loginItemService: StubAppService(status: .notRegistered)
        )

        manager.installDaemon()

        #expect(daemon.registerCallCount == 1)
        #expect(manager.daemonStatus == SMAppService.Status.enabled)
        #expect(manager.lastError == nil)
    }

    @Test("installDaemon surfaces service errors")
    func installDaemonStoresError() {
        let daemon = StubAppService(
            status: .notRegistered,
            registerResult: .failure(StubServiceError.registerFailed)
        )
        let manager = PrivilegedHelperManager(
            daemonService: daemon,
            loginItemService: StubAppService(status: .notRegistered)
        )

        manager.installDaemon()

        #expect(manager.daemonStatus == SMAppService.Status.notRegistered)
        #expect(manager.lastError == StubServiceError.registerFailed.localizedDescription)
        #expect(manager.lastUserError != StubServiceError.registerFailed.localizedDescription)
        #expect(manager.lastUserError?.contains("Curfew helper") == true)
        #expect(manager.removalError == nil)
        #expect(manager.connectionState == .registrationFailed)
    }

    @Test("daemon status reconciliation exposes the authoritative active record")
    func daemonStatusReconciliation() async {
        let record = LockoutDeadlineRecord(
            lockoutStartedAt: Date(),
            scheduledUnlockAt: Date().addingTimeInterval(600),
            kind: .scheduledTime
        )
        let rpc = StubDaemonRPC(statusResult: .success(PrivilegedDaemonStatus(
            activeRecord: record,
            lastHeartbeatAt: Date(),
            shutdownIssued: false
        )))
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: rpc
        )

        let status = await manager.reconcileDaemonStatus()

        #expect(status?.activeRecord == record)
        #expect(manager.connectionState == .ready)
    }

    @Test("unavailable daemon RPC is surfaced as enforcement health")
    func unavailableDaemonRPCIsSurfaced() async {
        let rpc = StubDaemonRPC(statusResult: .failure(PrivilegedDaemonRPCError.unavailable))
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: rpc
        )

        _ = await manager.reconcileDaemonStatus()

        #expect(manager.connectionState == .unavailable)
        #expect(manager.enforcementAvailability == .unavailable)
        #expect(manager.lastError == PrivilegedDaemonRPCError.unavailable.localizedDescription)
    }

    @Test("connection states map to enforcement availability")
    func connectionStatesMapToEnforcementAvailability() {
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .notRegistered),
            loginItemService: StubAppService(status: .notRegistered)
        )

        // Before registration is read, the default reading proves nothing.
        #expect(manager.enforcementAvailability == .unavailable)
        // Read and never installed: not required for a healthy Curfew.
        manager.refreshStatus()
        #expect(manager.enforcementAvailability == .notRequired)
        manager.seedConnectionStateForTesting(.unauthorized)
        #expect(manager.enforcementAvailability == .unauthorized)
        manager.seedConnectionStateForTesting(.stale)
        #expect(manager.enforcementAvailability == .stale)
        manager.seedConnectionStateForTesting(.registrationFailed)
        #expect(manager.enforcementAvailability == .registrationFailed)
        manager.seedConnectionStateForTesting(.ready)
        #expect(manager.enforcementAvailability == .ready)
    }

    @Test("Helper removal and repair invalidate previously accepted Sunrise plans")
    func sunriseOwnershipChangesWithHelperLifecycle() async {
        let daemon = StubAppService(status: .enabled, registerResult: .success(.enabled))
        let rpc = StubDaemonRPC(statusResult: .success(PrivilegedDaemonStatus(
            activeRecord: nil, lastHeartbeatAt: nil, shutdownIssued: false
        )), prepareResult: .success(()))
        let manager = PrivilegedHelperManager(
            daemonService: daemon, loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: rpc
        )
        let original = manager.sunriseOwnershipRevision
        await manager.uninstallDaemon()
        #expect(manager.sunriseOwnershipRevision > original)
        let removed = manager.sunriseOwnershipRevision
        manager.installDaemon()
        #expect(manager.sunriseOwnershipRevision > removed)
        let installed = manager.sunriseOwnershipRevision
        manager.maintenancePaused = true
        #expect(manager.sunriseOwnershipRevision > installed)
    }

    @Test("uninstall does not unregister the daemon during an active lockout")
    func uninstallRejectedDuringActiveLockout() async {
        let daemon = StubAppService(status: .enabled)
        let rpc = StubDaemonRPC(
            statusResult: .success(PrivilegedDaemonStatus(
                activeRecord: nil,
                lastHeartbeatAt: nil,
                shutdownIssued: false
            )),
            prepareResult: .failure(PrivilegedDaemonRPCError.activeLockout)
        )
        let manager = PrivilegedHelperManager(
            daemonService: daemon,
            loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: rpc
        )

        await manager.uninstallDaemon()

        #expect(daemon.unregisterCallCount == 0)
        #expect(manager.lastError == PrivilegedDaemonRPCError.activeLockout.localizedDescription)
    }

    @Test("registerLoginItem and unregisterLoginItem use the login item service")
    func loginItemRegistrationFlows() {
        let loginItem = StubAppService(status: .notRegistered, registerResult: .success(.enabled))
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .notRegistered),
            loginItemService: loginItem
        )

        manager.registerLoginItem()
        #expect(loginItem.registerCallCount == 1)
        #expect(manager.loginItemStatus == SMAppService.Status.enabled)

        loginItem.status = .enabled
        loginItem.unregisterResult = .success(.notRegistered)
        manager.unregisterLoginItem()
        #expect(loginItem.unregisterCallCount == 1)
        #expect(manager.loginItemStatus == SMAppService.Status.notRegistered)
    }

    @Test("A failed wake completion is not acknowledged")
    func failedWakeCompletionRequiresRetry() async {
        let rpc = StubDaemonRPC(
            statusResult: .success(PrivilegedDaemonStatus(
                activeRecord: nil,
                lastHeartbeatAt: nil,
                shutdownIssued: false
            )),
            completionResult: .failure(PrivilegedDaemonRPCError.stale)
        )
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: rpc
        )
        let acknowledged: Bool = await manager.completeLockout(
            lockoutID: UUID(),
            reason: .accountWakeRelease
        )
        #expect(!acknowledged)
        #expect(manager.connectionState == .stale)
    }

    @Test("Studio uninstall unregisters both services and reports any failure")
    func studioUninstallRegistrationCleanup() {
        let daemon = StubAppService(
            status: .enabled,
            unregisterResult: .failure(StubServiceError.unregisterFailed)
        )
        let loginItem = StubAppService(status: .enabled)
        let manager = PrivilegedHelperManager(daemonService: daemon, loginItemService: loginItem)

        let failures = manager.unregisterForUninstall()

        #expect(daemon.unregisterCallCount == 1)
        #expect(loginItem.unregisterCallCount == 1)
        #expect(failures.count == 1)
        #expect(failures[0].contains("daemon"))
        #expect(manager.daemonStatus == .enabled)
        #expect(manager.loginItemStatus == .notRegistered)
    }
}

extension PrivilegedHelperManagerTests {
    @Test("removalError is populated only when removing the helper fails")
    func removalErrorScopedToRemoval() async {
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(
                status: .enabled,
                unregisterResult: .failure(StubServiceError.unregisterFailed)
            ),
            loginItemService: StubAppService(status: .notRegistered),
            daemonRPC: StubDaemonRPC(
                statusResult: .failure(PrivilegedDaemonRPCError.unavailable)
            )
        )

        _ = await manager.reconcileDaemonStatus()
        #expect(manager.lastUserError == PrivilegedDaemonRPCError.unavailable.localizedDescription)
        #expect(manager.removalError == nil)

        await manager.uninstallDaemon()
        #expect(manager.removalError != nil)
        #expect(manager.removalError != StubServiceError.unregisterFailed.localizedDescription)
        #expect(manager.removalError?.contains("Curfew helper") == true)
    }

    @Test("A fresh daemon file cannot make a rejected authenticated connection ready")
    func remoteReadinessRequiresAuthenticatedConnection() throws {
        let now = Date()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-helper-auth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let heartbeat = root.appendingPathComponent(".daemon-alive")
        try Data("alive".utf8).write(to: heartbeat)
        try FileManager.default.setAttributes(
            [.modificationDate: now],
            ofItemAtPath: heartbeat.path
        )
        let manager = PrivilegedHelperManager(
            daemonService: StubAppService(status: .enabled),
            loginItemService: StubAppService(status: .notRegistered),
            daemonHeartbeatURL: heartbeat,
            now: { now },
            flavor: .production,
            liveEnforcementOwner: { nil }
        )
        manager.refreshStatus()
        for state in [
            PrivilegedHelperManager.ConnectionState.unavailable,
            .unauthorized,
            .stale,
            .registrationFailed
        ] {
            manager.seedConnectionStateForTesting(state)
            #expect(!manager.isRemoteLockEnforcementAvailable)
        }
        manager.seedConnectionStateForTesting(.ready)
        #expect(manager.isRemoteLockEnforcementAvailable)
    }
}
