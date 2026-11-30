import CurfewKit
import Foundation
import ServiceManagement

/// Recovers a root daemon that cannot restart itself after an upgrade, such as
/// one shipped before daemons watched their own file.
@MainActor
final class DaemonUpgradeRecovery {
    private static let attemptedKey = "curfew.daemon.upgradeRepairVersion.v1"
    private static let owedKey = "curfew.daemon.registrationOwed.v1"
    private let preferences: UserDefaults
    private let retryDelay: Duration
    private var unreachable = ContinuousFault<Bool>()
    private var restoreAttempted = false
    private var running = false

    nonisolated init(preferences: UserDefaults = .standard, retryDelay: Duration = .seconds(1)) {
        self.preferences = preferences
        self.retryDelay = retryDelay
    }

    /// - Returns: Whether this call registered the daemon again.
    @discardableResult
    func evaluate(
        helper: PrivilegedHelperManager, appVersion: String,
        lockoutActive: @escaping @MainActor () -> Bool, now: Date = Date()
    ) async -> Bool {
        guard !running, helper.hasReadDaemonStatus, !helper.maintenancePaused,
              !helper.repairInProgress, !helper.installationInProgress else { return false }
        running = true
        defer { running = false }
        if preferences.bool(forKey: Self.owedKey) {
            return await restoreLostRegistration(helper)
        }
        let isUnreachable = helper.daemonStatus == .enabled &&
            helper.connectionState == .unavailable
        let unreachableFor = unreachable.observe(isUnreachable ? true : nil, at: now)
        guard isUnreachable, UpgradeRegistrationPolicy.shouldReregister(
            faultFor: unreachableFor, grace: UpgradeRegistrationPolicy.daemonGrace,
            appVersion: appVersion,
            attemptedVersion: preferences.string(forKey: Self.attemptedKey),
            lockoutActive: lockoutActive()
        ) else { return false }
        preferences.set(appVersion, forKey: Self.attemptedKey)
        // Recorded before the removal, so quitting midway cannot lose the helper.
        preferences.set(true, forKey: Self.owedKey)
        restoreAttempted = true
        let removalStarted = await helper.replaceUnreachableDaemonRegistration(
            lockoutActive: lockoutActive, retryDelay: retryDelay
        )
        if !removalStarted {
            // Nothing was touched, so this version has not used its attempt.
            preferences.removeObject(forKey: Self.attemptedKey)
            preferences.removeObject(forKey: Self.owedKey)
            restoreAttempted = false
        }
        forgetDebtIfRegistered(helper)
        return helper.connectionState == .ready
    }

    /// One attempt per launch: a refused registration needs the person, and the
    /// helper settings already say so.
    private func restoreLostRegistration(_ helper: PrivilegedHelperManager) async -> Bool {
        forgetDebtIfRegistered(helper)
        guard preferences.bool(forKey: Self.owedKey), !restoreAttempted else { return false }
        restoreAttempted = true
        await helper.installAndConnectDaemon()
        forgetDebtIfRegistered(helper)
        return helper.connectionState == .ready
    }

    private func forgetDebtIfRegistered(_ helper: PrivilegedHelperManager) {
        if helper.daemonStatus == .enabled || helper.daemonStatus == .requiresApproval {
            preferences.removeObject(forKey: Self.owedKey)
        }
    }
}
