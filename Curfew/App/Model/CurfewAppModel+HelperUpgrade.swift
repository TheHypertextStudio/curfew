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
        Task { [weak self] in
            guard let self else { return }
            // Asked again immediately before any removal.
            let blocked: @MainActor () -> Bool = { [weak self] in
                self?.helperRemovalWouldRiskLockout ?? true
            }
            await backgroundServiceManager.recoverAfterUpgrade(
                appVersion: appVersion, lockoutActive: blocked
            )
            guard featureFlags.privilegedHelperEnabled else { return }
            if await daemonUpgradeRecovery.evaluate(
                helper: privilegedHelperManager, appVersion: appVersion, lockoutActive: blocked
            ) {
                // A lockout that began during the replacement was not armed.
                await reconcilePrivilegedDaemonState()
            }
        }
    }

    /// Warnings count too: a lockout is minutes away and a removal can fail.
    var helperRemovalWouldRiskLockout: Bool {
        state.phase == .locked || state.phase == .warning ||
            lockoutDeadlineStore.load().map { Date() < $0.scheduledUnlockAt } ?? false
    }
}
