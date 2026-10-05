import AppKit
import Foundation

@MainActor
extension CurfewAppModel {
    /// Starts the 1 Hz enforcement tick. Safe to call repeatedly; no-ops
    /// when onboarding is incomplete or the timer is already armed.
    func start() {
        guard settings.hasCompletedInitialSetup, !started else { return }
        started = true
        notificationManager.requestPermissionIfNeeded()
        backgroundServiceManager.ensureRegistered()
        installRespawnGuardIfNeeded()
        startEnforcementReassertionObservers()
        tick()
        if !RuntimeEnvironment.isUnitTestHost {
            enforcementActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Curfew schedule enforcement"
            )
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopEnforcementForUninstall() {
        timer?.invalidate()
        timer = nil
        started = false
        if let enforcementActivity {
            ProcessInfo.processInfo.endActivity(enforcementActivity)
            self.enforcementActivity = nil
        }
        for observer in enforcementWakeObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        enforcementWakeObservers.removeAll()
        cancellables.removeAll()
        shutdownWorkflow = ShutdownWorkflow()
        lockoutKeyInterceptor.stop()
        state = CurfewEvaluation(
            phase: .working,
            warningStage: .none,
            minutesRemaining: 0,
            canRequestExtension: false,
            lockDate: nil,
            unlockDate: nil
        )
        reconcileEnforcementOwnership()
        overlayCoordinator.updateOverlays(
            for: state,
            model: self, lockoutMessage: lockoutMessage
        )
        shutDownPresence()
        browserNativeRuntime.stop()
        mcpRequestMonitor.stop()
        mcpSocketServer.stop()
        cloudKitSyncEngine.stop()
        accountSyncEngine.stop()
        calendarMonitor.stop()
        deviceRegistry.stop()
    }
}
