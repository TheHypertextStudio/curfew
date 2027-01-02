import CurfewKit
import Foundation
import OSLog

private let statusMirrorLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "studio.hypertext.curfew",
    category: "observed-status"
)

/// The always-on display clock and the transient confirmation flags it drives.
/// Split from the main class body so the two concerns — "what advances the UI
/// every second" and "what enforcement arming means for `start()`" — read as
/// one cohesive unit, separate from the property bag and init.
@MainActor
extension CurfewAppModel {
    /// Whether enforcement is armed (the full `tick()` runs).
    var isEnforcementRunning: Bool {
        started
    }

    /// Starts the 1 Hz **display clock** — the timer that advances `currentTime`
    /// and re-derives the observed display state every second. Unlike ``start()``
    /// (which *arms enforcement*), this has no onboarding or arming guard and
    /// runs whenever the app has UI, so the countdown, sky, and health stay live
    /// even when Curfew is off or enforcement hasn't armed yet. Idempotent.
    ///
    /// The timer target dispatches to the full ``tick()`` once armed
    /// (`started`), or the side-effect-free ``displayTick()`` while disarmed —
    /// so a disarmed app is live but never locks the Mac.
    func beginDisplayClock() {
        guard timer == nil else { return }
        startEnforcementReassertionObservers()
        displayTick()
        // The stage follows the beat from here on, armed or not, so an open
        // Sunrise gate is drawn even while enforcement is disarmed. A demo
        // starts following when its scenario sets the scene.
        if !isDemoSession {
            curfewStage.follow(self)
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated { self?.handleTimerFire(timer) }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Guarded `isAccessibilityTrusted` setter — the only place that mutates it.
    /// A denied→granted transition raises the transient "granted" confirmation.
    func setAccessibilityTrusted(_ trusted: Bool) {
        guard isAccessibilityTrusted != trusted else { return }
        let becameGranted = !isAccessibilityTrusted && trusted
        isAccessibilityTrusted = trusted
        if becameGranted {
            flagAccessibilityGranted()
        }
    }

    /// Guarded `enforcementHealth` setter — the only place that mutates it.
    func setEnforcementHealth(_ health: EnforcementHealth) {
        if enforcementHealth != health {
            enforcementHealth = health
        }
    }

    /// Appends to the published override log — the only place that mutates it.
    func appendOverrideEvent(_ event: OverrideEvent) {
        overrideEvents.append(event)
    }

    /// The disarmed clock cycle: refresh the display and health with **no**
    /// enforcement side-effects (overlay, key shield, shutdown, notifications,
    /// durable-deadline writes) — so the countdown, sky, and health badge stay
    /// live, and stuck notices clear, without ever locking the Mac.
    func displayTick() {
        refreshDisplayState()
        pollAndUpdateEnforcementHealth()
        publishObservedStatusIfDue()
        if !isEnforcementRunning, !privilegedHelperManager.maintenancePaused {
            publishDeviceStatusHeartbeatIfDue()
        }
        mirrorWidgetState()
    }

    /// Publish only the state this process actually settled, never a schedule
    /// forecast. Tests must inject a temporary publisher to avoid touching the
    /// running user's status file.
    func publishObservedStatusIfDue() {
        guard !isDemoSession,
              !RuntimeEnvironment.isUnitTestHost || observedStatusPublisherWasInjected
        else { return }
        do {
            let activeGate: String? = switch beat.scene {
            case .sunrise: "sunrise"
            case .evening: "evening"
            default: nil
            }
            try observedStatusPublisher.publish(
                evaluation: state,
                observedAt: currentTime,
                enforcementRunning: isEnforcementRunning,
                ownsLockout: isEnforcingLockout,
                protectionHealthy: enforcementHealth.isFullyActive &&
                    !privilegedHelperManager.maintenancePaused,
                healthCode: enforcementHealth.diagnosticCode,
                maintenancePaused: privilegedHelperManager.maintenancePaused,
                overrideEndsAt: overrideReleaseEnd,
                activeGate: activeGate,
                mode: effectiveSchedule.rule(for: state.lockDate ?? currentTime).mode
            )
        } catch {
            statusMirrorLogger.error(
                "unable to publish local status: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Advances `currentTime` and re-derives observed display state — the
    /// side-effect-free half shared by ``tick()`` (`+Lifecycle`) and
    /// ``displayTick()``. Runs the engine only once onboarding is complete;
    /// pre-onboarding it leaves `state` at the seeded `.dayOff` while still
    /// advancing the clock.
    func refreshDisplayState() {
        currentTime = enforcementClock()
        licenseGate.reevaluateEligibility()
        defer { advanceRestExperience() }

        // Idle sampling lives at the top so downstream surfaces (and any
        // consumers observing `isUserIdle`) see today's true state before the
        // engine runs. `sample()` fires `onIdleStateChanged` only on
        // transitions, so 1 Hz polling costs one CGEventSource read.
        idleWatcher.sample()

        // The app heartbeat (`touchAppHeartbeat()`) is armed-only — it exists
        // for the privileged daemon's durable-deadline shutdown path, which
        // can't fire while disarmed — so it's written from `tick()`, not here.

        if Self.dayToken(for: currentTime) != currentDayToken {
            handleDayRollover(to: Self.dayToken(for: currentTime))
        }

        adoptExternalScheduleIfNeeded()
        adoptExternalPreferencesIfNeeded()
        compensateForMovedWallClock()
        applyPendingScheduleIfNeeded(now: currentTime)

        resetPersistentWeeklyBudgetsIfNeeded()
        // Guard writes behind equality checks so an unchanged tick does not fire
        // observation — otherwise every SwiftUI surface bound to the model
        // redraws once per second regardless of whether anything moved.
        if extensionsRemaining != extensionTracker.remaining {
            extensionsRemaining = extensionTracker.remaining
        }
        if overridesRemaining != overrideTracker.remaining {
            overridesRemaining = overrideTracker.remaining
        }

        // Pre-onboarding: keep the seeded `.dayOff` evaluation, but the clock
        // (and thus the time-of-day sky) still advances above.
        guard settings.hasCompletedInitialSetup else { return }

        let schedule = effectiveSchedule
        let todayRule = schedule.rule(for: Weekday(from: currentTime))
        let workedToday = todayRule.mode == .time ? 0 : workedMinutesToday(at: currentTime)
        let newState = enforcementEngine.evaluate(
            at: currentTime,
            schedule: schedule,
            extensionMinutesGrantedToday: extensionMinutesGrantedToday + snoozeMinutesGrantedToday,
            overrideUntil: accountReleaseOverrideUntil() ?? overrideUntil,
            warningIntervals: settings.warningIntervals,
            workedMinutesToday: workedToday,
            lockoutStartedAt: activeLockoutStartedAt
        )
        retainScheduledRestInterval(from: newState)
        if state != newState {
            state = newState
        }
        // After the evaluation, so a raise is held whenever this tick is locked.
        applyPendingLimitsIfNeeded(now: currentTime)
    }

    /// Re-evaluate after a user action that changes enforcement inputs
    /// (extension, snooze, override), so the change takes effect, and reaches
    /// the widget, now rather than on the next tick.
    func refreshAfterUserAction() {
        runTickCycle()
    }

    /// Timer-target bridge. Swift `Timer` requires a `@objc` selector, and the
    /// tick methods must remain callable from Swift too, so we trampoline here.
    @objc
    func handleTimerFire(_ timer: Timer) {
        runTickCycle()
    }

    /// Runs the full enforcement ``tick()`` once armed, or only the
    /// side-effect-free ``displayTick()`` while disarmed — so acting on a
    /// live-but-disarmed surface (e.g. tapping "extend" while Curfew is off)
    /// never triggers lockout side-effects. Shared by the timer callback and
    /// by user actions that need an immediate re-evaluation.
    private func runTickCycle() {
        retryMCPGrantAcknowledgementsIfDue()
        if started {
            tick()
        } else {
            displayTick()
        }
    }

    /// Raises the transient "schedule change applied" confirmation. Called
    /// from ``applyPendingScheduleIfNeeded`` at the pending→applied moment.
    func flagScheduleChangeApplied() {
        raiseTransientFlag(
            \.scheduleChangeJustApplied,
            dismissTask: \.scheduleAppliedDismissTask,
            after: 3
        )
    }

    /// Raises the transient "Accessibility granted" confirmation. Called from
    /// ``setAccessibilityTrusted(_:)`` on a denied→granted transition.
    func flagAccessibilityGranted() {
        raiseTransientFlag(
            \.accessibilityJustGranted,
            dismissTask: \.accessibilityGrantedDismissTask,
            after: 2
        )
    }

    /// Sets `flag` true, then clears it after `seconds` unless a fresher call
    /// to this method (for the same `flag`) cancels the wait first. Shared
    /// mechanism behind both transient UI confirmations above: set once,
    /// self-dismiss once, no duplicated cancel/sleep/clear sequence per flag.
    private func raiseTransientFlag(
        _ flag: ReferenceWritableKeyPath<CurfewAppModel, Bool>,
        dismissTask: ReferenceWritableKeyPath<CurfewAppModel, Task<Void, Never>?>,
        after seconds: Double
    ) {
        self[keyPath: flag] = true
        self[keyPath: dismissTask]?.cancel()
        self[keyPath: dismissTask] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?[keyPath: flag] = false
        }
    }
}
