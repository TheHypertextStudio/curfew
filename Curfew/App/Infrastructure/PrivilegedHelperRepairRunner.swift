import CurfewKit
import Foundation
import ServiceManagement

/// Coordinates LaunchDaemon registration and verification transitions for
/// ``PrivilegedHelperManager``.
@MainActor
enum PrivilegedHelperRepairRunner {
    static func installAndConnectDaemon(manager: PrivilegedHelperManager) async {
        guard !manager.installationInProgress, !manager.repairInProgress else { return }
        manager.installationInProgress = true
        defer { manager.installationInProgress = false }
        manager.installDaemon()
        guard manager.daemonStatus == .enabled else { return }
        do {
            try await verifyRepairedConnection(manager: manager, contextIsCurrent: { true })
        } catch {
            manager.connectionState = .unavailable
            manager.lastError = error.localizedDescription
        }
    }

    static func reconnectBackgroundProtection(
        manager: PrivilegedHelperManager,
        quiesce: @escaping DaemonRegistrationRepair.Step,
        legacyAdmission: @escaping DaemonRegistrationRepair.Step,
        contextIsCurrent: @escaping @MainActor () -> Bool,
        resume: @escaping @MainActor () -> Void
    ) async {
        guard !manager.repairInProgress, !manager.installationInProgress else { return }
        manager.repairInProgress = true
        defer { manager.repairInProgress = false }
        manager.lastError = nil
        let admit: DaemonRegistrationRepair.Step = {
            do {
                let status = try await manager.daemonRPC.status()
                guard status.activeRecord == nil, !status.shutdownIssued else {
                    throw PrivilegedEnforcementError.activeLockout
                }
            } catch PrivilegedDaemonRPCError.unavailable {
                try await legacyAdmission()
            }
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
        }
        do {
            try await manager.registrationRepair.run(
                quiesce: {
                    try await admit()
                    try await quiesce()
                },
                admit: {
                    try await admit()
                    manager.maintenancePaused = true
                    manager.connectionState = .unavailable
                },
                unregister: {
                    if manager.daemonService.status != .notRegistered {
                        try await manager.daemonService.unregisterAndWait()
                    }
                },
                register: {
                    try manager.daemonService.register()
                    manager.refreshStatus()
                },
                verify: {
                    try await verifyRepairedConnection(
                        manager: manager,
                        contextIsCurrent: contextIsCurrent
                    )
                },
                resume: resume
            )
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
            manager.maintenancePaused = false
        } catch {
            manager.refreshStatus()
            manager.connectionState = .unavailable
            manager.lastError = error.localizedDescription
        }
    }

    private static func verifyRepairedConnection(
        manager: PrivilegedHelperManager,
        contextIsCurrent: @MainActor () -> Bool
    ) async throws {
        for _ in 0 ..< 10 {
            try Task.checkCancellation()
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
            if await manager.reconcileDaemonStatus() != nil,
               manager.connectionState == .ready, manager.isDaemonResponding {
                return
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw PrivilegedDaemonRPCError.unavailable
    }

    static func prepareForFullUninstall(manager: PrivilegedHelperManager) async -> Bool {
        guard !manager.repairInProgress else { return false }
        manager.lastError = nil
        manager.refreshStatus()
        if manager.daemonStatus == .enabled {
            await manager.uninstallDaemon()
            guard manager.daemonStatus == .notRegistered, manager.lastError == nil else {
                return false
            }
        } else if manager.daemonStatus == .requiresApproval {
            do {
                try manager.daemonService.unregister()
                manager.setDaemonStatusForMaintenance(.notRegistered)
            } catch {
                manager.lastError = error.localizedDescription
                manager.connectionState = .registrationFailed
                return false
            }
        }

        if manager.loginItemStatus == .enabled || manager.loginItemStatus == .requiresApproval {
            manager.unregisterLoginItem()
        }
        return manager.lastError == nil
    }

    static func unregisterForUninstall(manager: PrivilegedHelperManager) -> [String] {
        var failures: [String] = []
        if manager.daemonService.status != .notRegistered,
           manager.daemonService.status != .notFound {
            do {
                try manager.daemonService.unregister()
            } catch {
                failures.append("Privileged daemon: \(error.localizedDescription)")
            }
        }
        if manager.loginItemService.status != .notRegistered,
           manager.loginItemService.status != .notFound {
            do {
                try manager.loginItemService.unregister()
            } catch {
                failures.append("Login item: \(error.localizedDescription)")
            }
        }
        manager.refreshStatus()
        manager.lastError = failures.first
        return failures
    }
}
