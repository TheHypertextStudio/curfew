import AppKit
import CurfewKit
import Foundation

@MainActor
extension CurfewAppModel {
    /// Repairs helpers that an app replacement left behind. See
    /// `Documentation/background-enforcement.md`.
    func recoverHelpersAfterUpgradeIfNeeded() {
        guard BackgroundServiceManager.automaticRegistrationAllowed, !isDemoSession,
              !runtimeState.helperUpgradeCheckInFlight,
              abs(currentTime.timeIntervalSince(runtimeState.lastHelperUpgradeCheckAt)) >= 30,
              let appVersion = Bundle.main
                  .object(forInfoDictionaryKey: "CFBundleVersion") as? String
        else { return }
        runtimeState.lastHelperUpgradeCheckAt = currentTime
        let installedVersion = BundleVersion.read(application: Bundle.main.bundleURL)
        if backgroundServiceManager.shouldQuitForReplacement(
            runningVersion: appVersion, installedVersion: installedVersion,
            mayQuit: mayQuitForReplacement
        ) {
            NSApp.terminate(nil)
            return
        }
        // A copy still running after its own bundle was replaced must not
        // register anything on the new bundle's behalf.
        guard installedVersion == appVersion else { return }
        runtimeState.helperUpgradeCheckInFlight = true
        Task { [weak self] in
            guard let self else { return }
            defer { runtimeState.helperUpgradeCheckInFlight = false }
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

    /// The supervisor opens the new copy in the background, so an open window
    /// would close and not come back.
    private var mayQuitForReplacement: Bool {
        !helperRemovalWouldRiskLockout && !beat.isCovering && !NSApp.isActive
            && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    /// Warnings count too: a lockout is minutes away and a removal can fail.
    var helperRemovalWouldRiskLockout: Bool {
        state.phase == .locked || state.phase == .warning ||
            lockoutDeadlineStore.load().map { Date() < $0.scheduledUnlockAt } ?? false
    }
}
