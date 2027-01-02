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
            manager.recordFailure(error, during: .install)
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
        manager.clearError()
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
            try await manager.registrationRepair.run(.init(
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
            ))
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
            manager.maintenancePaused = false
        } catch {
            manager.refreshStatus()
            manager.connectionState = .unavailable
            manager.recordFailure(error, during: .reconnect)
        }
    }

    /// Replaces the registration of a daemon that stopped answering after an
    /// upgrade. The running daemon holds a replaced binary and cannot be asked
    /// to restart, and removing its registration needs no administrator.
    ///
    /// - Returns: Whether it got as far as removing the registration.
    static func replaceUnreachableDaemonRegistration(
        manager: PrivilegedHelperManager,
        lockoutActive: @escaping @MainActor () -> Bool, retryDelay: Duration
    ) async -> Bool {
        guard !manager.repairInProgress, !manager.installationInProgress else { return false }
        manager.repairInProgress = true
        defer { manager.repairInProgress = false }
        var removalStarted = false
        do {
            try await manager.registrationRepair.run(.init(
                quiesce: {},
                admit: {
                    do {
                        _ = try await manager.daemonRPC.status()
                    } catch PrivilegedDaemonRPCError.unavailable {
                        // Asked last, because a lockout can begin while the
                        // status request is waiting.
                        guard !lockoutActive() else {
                            throw PrivilegedEnforcementError.activeLockout
                        }
                        return
                    }
                    throw HelperMaintenanceError.changedState
                },
                unregister: {
                    removalStarted = true
                    try await manager.daemonService.unregisterAndWait()
                },
                register: { try await registerDaemon(manager: manager, retryDelay: retryDelay) },
                verify: {
                    try await verifyRepairedConnection(manager: manager, contextIsCurrent: { true })
                },
                resume: {}
            ))
        } catch {
            manager.refreshStatus()
            if manager.daemonStatus == .enabled {
                await manager.reconcileDaemonStatus()
            } else {
                // `.unavailable` with no registration reads as "never installed"
                // and would hide that protection was lost.
                manager.connectionState = .registrationFailed
                manager.recordFailure(error, during: .install)
            }
        }
        return removalStarted
    }

    private static func registerDaemon(
        manager: PrivilegedHelperManager, retryDelay: Duration
    ) async throws {
        for _ in 1 ..< 3 {
            do {
                try manager.daemonService.register()
                manager.refreshStatus()
                return
            } catch {
                try await Task.sleep(for: retryDelay)
            }
        }
        try manager.daemonService.register()
        manager.refreshStatus()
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
        manager.clearError()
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
                manager.recordFailure(error, during: .remove)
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
        var firstFailure: (error: Error, operation: PrivilegedHelperManager.Operation)?
        if manager.daemonService.status != .notRegistered,
           manager.daemonService.status != .notFound {
            do {
                try manager.daemonService.unregister()
            } catch {
                failures.append("Privileged daemon: \(error.localizedDescription)")
                if firstFailure == nil {
                    firstFailure = (error, .remove)
                }
            }
        }
        if manager.loginItemService.status != .notRegistered,
           manager.loginItemService.status != .notFound {
            do {
                try manager.loginItemService.unregister()
            } catch {
                failures.append("Login item: \(error.localizedDescription)")
                if firstFailure == nil {
                    firstFailure = (error, .loginItem)
                }
            }
        }
        manager.refreshStatus()
        if let firstFailure {
            manager.recordFailure(
                firstFailure.error,
                during: firstFailure.operation,
                diagnosticMessage: failures.first
            )
        } else {
            manager.clearError()
        }
        return failures
    }
}
