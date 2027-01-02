import AppKit
import CurfewKit
import Foundation

/// Enforcement re-assertion wiring for `CurfewAppModel`: recovers a degraded
/// lockout when the user returns to the Mac, on app activation and on system
/// wake.
///
/// A lockout can silently degrade while the Mac sleeps or another app is
/// front-most — macOS may disable the keyboard shield's event tap, and the
/// lockout overlay can lose its front-most z-order. The AppDelegate forwards
/// `applicationDidBecomeActive` here, and the model itself observes
/// `NSWorkspace.didWakeNotification` / `screensDidWakeNotification` (registered
/// in `start()`), so a returning user lands on a fully-restored lockout rather
/// than a hollow one.
///
/// Split into its own file so the decision (a pure
/// ``EnforcementReassertionPolicy``) and its thin system-side effects live in
/// one place, keeping the tick loop and the main class body focused.
@MainActor
extension CurfewAppModel {
    /// Re-polls enforcement health, then re-asserts the lockout shield and
    /// overlay when the model is in a locked phase. Returns the decision so
    /// callers (and tests) can see whether a re-assertion happened.
    ///
    /// Always re-polls health first so a permission revoked while the Mac was
    /// away surfaces the instant the user returns — even when no re-assertion is
    /// warranted. The re-assertion side effects themselves are already
    /// test-host-guarded: ``LockoutKeyInterceptor/start()`` no-ops under the unit
    /// test host (it would otherwise raise the Accessibility prompt), and the
    /// overlay re-order touches only already-created windows.
    ///
    /// - Returns: ``EnforcementReassertion/reassert`` when enforcement was
    ///   re-asserted, otherwise ``EnforcementReassertion/noop``.
    @discardableResult
    func reassertEnforcementIfNeeded() -> EnforcementReassertion {
        licenseGate.reevaluateEligibility()
        guard !isDemoSession else {
            curfewStage.reconcileRestVisibility()
            curfewStage.reassertLockoutFrontmost()
            return .noop
        }
        guard !privilegedHelperManager.maintenancePaused else { return .noop }
        pollAndUpdateEnforcementHealth()
        curfewStage.reconcileRestVisibility()

        let tapIsActive = tapLivenessOverride?() ?? lockoutKeyInterceptor.isEnabled
        let decision = EnforcementReassertionPolicy.decide(
            phase: state.phase,
            tapIsActive: tapIsActive
        )

        guard decision == .reassert, isEnforcingLockout else { return .noop }

        // Restart the keyboard shield (idempotent; no-ops if the tap is already
        // live, and skipped entirely under the unit-test host) and bring the
        // lockout overlay back to the front of the z-order.
        updateLockoutInterception(for: state.phase)
        curfewStage.reassertLockoutFrontmost()
        return .reassert
    }

    /// Registers the system-wake observers that drive re-assertion. Called once
    /// from `start()`. Guarded by ``RuntimeEnvironment/isUnitTestHost`` so a
    /// re-signed test build never registers live `NSWorkspace` observers (which
    /// would fire during unrelated tests and reach into AppKit). App activation
    /// is wired separately through the AppDelegate.
    func startEnforcementReassertionObservers() {
        guard !RuntimeEnvironment.isUnitTestHost, reassertionObservers.isEmpty else { return }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification
        ] {
            let token = workspaceCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.curfewStage.restDisplaysHidden() }
            }
            reassertionObservers.append(token)
        }
        for (name, active) in [
            (NSWorkspace.sessionDidResignActiveNotification, false),
            (NSWorkspace.sessionDidBecomeActiveNotification, true)
        ] {
            let token = workspaceCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.handleRestSessionActivation(active)
                }
            }
            reassertionObservers.append(token)
        }
        for name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ] {
            let token = workspaceCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?
                        .handleRestWake(
                            displayDidWake: name == NSWorkspace
                                .screensDidWakeNotification
                        )
                }
            }
            reassertionObservers.append(token)
        }
    }

    private func handleRestSessionActivation(_ active: Bool) {
        restRuntime.handoff.sessionIsActive = active
        if active {
            handleRestWake()
            updateRestHandoff()
            curfewStage.restSessionActivated()
        } else {
            curfewStage.restSessionResigned()
        }
    }

    /// Resolve current schedule/authority before choosing the scene to reveal.
    /// Disarmed models remain disarmed; drawing policy never starts enforcement.
    func handleRestWake(displayDidWake: Bool = false) {
        #if DEBUG
            if isDemoSession {
                refreshDemoRestClock()
                _ = reassertEnforcementIfNeeded()
                if displayDidWake {
                    curfewStage.restDisplaysWoke()
                }
                return
            }
        #endif
        if isEnforcementRunning {
            tick()
        } else {
            displayTick()
        }
        _ = reassertEnforcementIfNeeded()
        // System wake may precede display wake (including a dark wake).
        // Refresh authority now, but leave the reveal asleep until screens wake.
        if displayDidWake {
            curfewStage.restDisplaysWoke()
        }
    }

    func handleSystemWake() {
        guard isEnforcementRunning else { return }
        handleRestWake()
    }
}
