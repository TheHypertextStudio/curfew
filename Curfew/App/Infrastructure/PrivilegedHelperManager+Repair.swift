import CurfewKit
import Foundation
import ServiceManagement

extension PrivilegedHelperManager {
    func installAndConnectDaemon() async {
        guard !installationInProgress, !repairInProgress else { return }
        installationInProgress = true
        defer { installationInProgress = false }
        installDaemon()
        guard daemonStatus == .enabled else { return }
        do {
            try await verifyRepairedConnection(contextIsCurrent: { true })
        } catch {
            connectionState = .unavailable
            lastError = error.localizedDescription
        }
    }

    func reconnectBackgroundProtection(
        quiesce: @escaping DaemonRegistrationRepair.Step,
        legacyAdmission: @escaping DaemonRegistrationRepair.Step,
        contextIsCurrent: @escaping @MainActor () -> Bool,
        resume: @escaping @MainActor () -> Void
    ) async {
        guard !repairInProgress, !installationInProgress else { return }
        repairInProgress = true
        defer { repairInProgress = false }
        lastError = nil
        let admit: DaemonRegistrationRepair.Step = { [self] in
            do {
                let status = try await daemonRPC.status()
                guard status.activeRecord == nil, !status.shutdownIssued else {
                    throw PrivilegedEnforcementError.activeLockout
                }
            } catch PrivilegedDaemonRPCError.unavailable {
                try await legacyAdmission()
            }
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
        }
        do {
            try await registrationRepair.run(
                quiesce: {
                    try await admit()
                    try await quiesce()
                },
                admit: { [self] in
                    try await admit()
                    maintenancePaused = true
                    connectionState = .unavailable
                },
                unregister: { [self] in
                    if daemonService.status != .notRegistered {
                        try await daemonService.unregisterAndWait()
                    }
                },
                register: { [self] in
                    try daemonService.register()
                    refreshStatus()
                },
                verify: { [self] in
                    try await verifyRepairedConnection(contextIsCurrent: contextIsCurrent)
                },
                resume: resume
            )
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
            maintenancePaused = false
        } catch {
            refreshStatus()
            connectionState = .unavailable
            lastError = error.localizedDescription
        }
    }

    /// Replaces the registration of a daemon that stopped answering after an
    /// upgrade. The running daemon holds a replaced binary and cannot be asked
    /// to restart, and removing its registration needs no administrator.
    ///
    /// - Returns: Whether it got as far as removing the registration.
    func replaceUnreachableDaemonRegistration(
        lockoutActive: @escaping @MainActor () -> Bool, retryDelay: Duration
    ) async -> Bool {
        guard !repairInProgress, !installationInProgress else { return false }
        repairInProgress = true
        defer { repairInProgress = false }
        var removalStarted = false
        do {
            try await registrationRepair.run(
                quiesce: {},
                admit: { [self] in
                    do {
                        _ = try await daemonRPC.status()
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
                unregister: { [self] in
                    removalStarted = true
                    try await daemonService.unregisterAndWait()
                },
                register: { [self] in try await registerDaemon(retryDelay: retryDelay) },
                verify: { [self] in
                    try await verifyRepairedConnection(contextIsCurrent: { true })
                },
                resume: {}
            )
        } catch {
            refreshStatus()
            if daemonStatus == .enabled {
                await reconcileDaemonStatus()
            } else {
                // `.unavailable` with no registration reads as "never installed"
                // and would hide that protection was lost.
                connectionState = .registrationFailed
                lastError = error.localizedDescription
            }
        }
        return removalStarted
    }

    private func registerDaemon(retryDelay: Duration) async throws {
        for _ in 1 ..< 3 {
            do {
                try daemonService.register()
                refreshStatus()
                return
            } catch {
                try await Task.sleep(for: retryDelay)
            }
        }
        try daemonService.register()
        refreshStatus()
    }

    private func verifyRepairedConnection(contextIsCurrent: @MainActor () -> Bool) async throws {
        for _ in 0 ..< 10 {
            try Task.checkCancellation()
            guard contextIsCurrent() else { throw HelperMaintenanceError.changedState }
            if await reconcileDaemonStatus() != nil,
               connectionState == .ready, isDaemonResponding {
                return
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw PrivilegedDaemonRPCError.unavailable
    }
}
