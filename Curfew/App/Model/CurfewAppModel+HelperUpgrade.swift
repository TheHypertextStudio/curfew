import CurfewKit
import Foundation

@MainActor
extension CurfewAppModel {
    /// Repairs helpers that an app replacement left behind. See
    /// `Documentation/background-enforcement.md`.
    func recoverHelpersAfterUpgradeIfNeeded() {
        guard BackgroundServiceManager.automaticRegistrationAllowed, !isDemoSession,
              let appVersion = Bundle.main
                  .object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              // A copy still running after its own bundle was replaced must not
              // register anything on the new bundle's behalf.
              BundleVersion.read(application: Bundle.main.bundleURL) == appVersion
        else { return }
        let now = currentTime
        let lockoutActive = state.phase == .locked ||
            lockoutDeadlineStore.load().map { now < $0.scheduledUnlockAt } ?? false
        Task { [weak self] in
            guard let self else { return }
            await backgroundServiceManager.recoverAfterUpgrade(
                appVersion: appVersion, lockoutActive: lockoutActive
            )
            guard featureFlags.privilegedHelperEnabled else { return }
            if await daemonUpgradeRecovery.evaluate(
                helper: privilegedHelperManager, appVersion: appVersion,
                lockoutActive: lockoutActive, now: now
            ) {
                // A lockout that began during the replacement was not armed.
                await reconcilePrivilegedDaemonState()
            }
        }
    }
}
