import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Value type that captures the window-level properties applied to all
/// overlay windows of a given kind. Centralising these in a struct means
/// the warning and lockout windows can each be described in one
/// place and reused for both initial creation and frame-update paths.
struct OverlayWindowConfiguration: Equatable {
    /// Window style flags — overlays use `.borderless` so no title bar appears.
    var styleMask: NSWindow.StyleMask

    /// Drawing priority. Warning and lockout windows must both appear above
    /// full-screen apps; input policy differs between the two phases.
    var level: NSWindow.Level

    /// When `true` the window is transparent to mouse input. Warning
    /// windows pass through clicks; the lockout window captures them.
    var ignoresMouseEvents: Bool

    /// Keeps the overlay over full-screen apps. Overlays never join every
    /// Space; each Space gets its own window (see ``SpaceWindows``).
    var collectionBehavior: NSWindow.CollectionBehavior

    /// Always `false` for overlays — they must stay full-screen.
    var isMovable: Bool

    /// Always `false` — overlays must not vanish when another app is focused.
    var hidesOnDeactivate: Bool

    /// Always `false` — overlays must not vanish when Curfew is hidden.
    var canHide = false
}

/// Manages the set of overlay `NSWindow` instances that visualise
/// ``CurfewEvaluation`` across every connected display.
///
/// One window per screen per overlay kind (warning / lockout) keeps
/// multi-monitor setups consistent. The coordinator creates windows lazily on
/// first need, updates them in-place on subsequent ticks, and tears them down
/// when the phase clears. `CurfewAppModel` calls
/// ``updateOverlays(for:model:)`` once per tick.
@MainActor
final class OverlayCoordinator {
    /// Whether this process must not put overlay windows on screen.
    ///
    /// True in a unit-test host, and false everywhere else — including the
    /// Debug demo-capture launch, which exists precisely to photograph these
    /// windows and opts in explicitly through `CURFEW_DEMO_FIXTURE=1`. The
    /// exemption cannot weaken the unit suite (which sets no such variable)
    /// or a Release build (where the demo machinery is not compiled).
    static var suppressesWindows: Bool {
        guard RuntimeEnvironment.isUnitTestHost else { return false }
        #if DEBUG
            return CurfewLaunchBehavior.demoScenario(
                environment: ProcessInfo.processInfo.environment
            ) == nil
        #else
            return true
        #endif
    }

    private var warningWindows = SpaceWindows<ObjectIdentifier, NSWindow>()
    /// A Space the person has not visited during a warning or lock has no
    /// window yet. The tick would add one within a second; these add it as
    /// soon as the slide lands.
    private lazy var warningSpaces = ActiveSpaceObserver { [weak self] in
        self?.warningSpaceChanged()
    }

    private lazy var lockoutSpaces = ActiveSpaceObserver { [weak self] in
        self?.lockoutSpaceChanged()
    }

    private let warningOverlayState = WarningOverlayState()
    private let lockoutWindows = RestWindowStore()
    private let noticeCoordinator = WarningNoticeCoordinator()
    /// The scene every lock window shares, from the lock's first window until
    /// its windows have faded away.
    private var lockScene: LockScene?
    private var restDisplayStates: [CGDirectDisplayID: RestDisplayPresentation] = [:]
    private var restLifecycle = RestDisplayLifecycle()
    private var restIsSleeping = false
    private var restHiddenAt: TimeInterval = 0
    private var restSessionIsActive = true
    private lazy var restVisibilityObserver = RestWindowVisibilityObserver { [weak self] in
        self?.reconcileRestVisibility()
        self?.lockoutCoverage.environmentChanged()
    }

    private weak var lockoutModel: CurfewAppModel?
    private lazy var lockoutFocus = LockoutFocusController(
        holdsFocus: { [weak self] in self?.lockoutModel?.restHandoffIsAmbient == false },
        onScreensChanged: { [weak self] in
            guard let self, let model = lockoutModel, !lockoutWindows.windows.isEmpty else {
                return
            }
            showLockoutWindows(model: model)
            lockoutCoverage.environmentChanged()
        }
    )
    private lazy var lockoutCoverage = LockoutCoverageMonitor(
        facts: { [weak self] in self?.lockoutCoverageFacts },
        onDecision: { [weak self] in self?.lockoutModel?.recordAuditLockoutCoverage($0) }
    )

    var restCanReveal: Bool {
        !restIsSleeping && restSessionIsActive
    }

    func restSessionResigned() {
        restSessionIsActive = false
        restDisplaysHidden()
    }

    func restSessionActivated() {
        restSessionIsActive = true
        restDisplaysWoke()
    }

    /// Reconciles the visible overlay windows with `state`. Called once per
    /// tick; creates, updates, or removes windows as needed. Hides irrelevant
    ///
    /// Guarded by ``suppressesWindows`` for the same reason as
    /// ``LockoutKeyInterceptor`` — its paired half — and every other side
    /// effect in the tick loop. Without it, any test that ticks a model into
    /// `.locked` throws a real `.screenSaver`-level window over whoever is
    /// running the suite, and the interceptor's own guard means the keyboard
    /// still works while the screen is covered. Tests that need to assert on
    /// overlay behaviour read the static `*WindowConfiguration` values, which
    /// this guard leaves untouched.
    func updateOverlays(for state: CurfewEvaluation, model: CurfewAppModel) {
        guard !Self.suppressesWindows else { return }
        if model.shouldPresentRestScreen {
            hideWarningWindows()
            noticeCoordinator.reset()
            showLockoutWindows(model: model)
        } else {
            hideLockoutWindows()
            switch state.phase {
            case .warning:
                warningOverlayState.curfew = model.upcomingCurfew
                warningOverlayState.pinnedNow = model.isDemoSession ? model.currentTime : nil
                showWarningWindows(
                    stage: state.warningStage,
                    secondsRemaining: WarningNoticeContent.secondsRemaining(
                        lockDate: state.lockDate,
                        minutesRemaining: state.minutesRemaining,
                        now: model.currentTime
                    )
                )
                noticeCoordinator.bind(to: model)
                noticeCoordinator.update(model.warningNoticeRequest)
            default:
                noticeCoordinator.reset()
                hideWarningWindows()
            }
        }
    }

    /// Uses the retained rest hosts for the morning reflection as well.
    func syncDaybreakOverlay(presented: Bool, model: CurfewAppModel) {
        guard !Self.suppressesWindows else { return }
        if presented || model.isEnforcingLockout {
            showLockoutWindows(model: model, message: model.lockoutMessage)
        } else {
            hideLockoutWindows()
        }
    }

    /// Restore the retained covering windows without replacing their content.
    func reassertLockoutFrontmost() {
        for window in lockoutWindows.windows.values {
            window.orderFrontRegardless()
        }
        lockoutFocus.reassert()
    }

    private func showWarningWindows(stage: WarningStage, secondsRemaining: Int) {
        guard ImmersiveWarningOverlayPolicy.isVisible(stage: stage) else {
            hideWarningWindows()
            return
        }

        if warningOverlayState.stage != stage, stage.showsEntryShimmer {
            warningOverlayState.entryStartedAt = Date()
            warningOverlayState.entryGeneration += 1
        }
        warningOverlayState.stage = stage
        warningOverlayState.secondsRemaining = secondsRemaining
        warningSpaces.start()
        let screens = NSScreen.screens
        let connected = Set(screens.map(ObjectIdentifier.init))
        for stale in warningWindows.removeDisplays(except: connected) {
            OverlayWindowReconciler.tearDownWindow(stale)
        }
        for screen in screens {
            let key = ObjectIdentifier(screen)
            for window in warningWindows.windows(for: key) where window.frame != screen.frame {
                window.setFrame(screen.frame, display: true)
            }
            _ = warningWindows.windowOnActiveSpace(for: key) { makeWarningWindow(on: screen) }
        }
    }

    /// The overlay for the Space the person is on. It fades in briefly because
    /// it can arrive after a Space switch has landed.
    private func makeWarningWindow(on screen: NSScreen) -> NSWindow {
        let window = OverlayPanel.make(
            frame: screen.frame,
            configuration: Self.warningWindowConfiguration,
            screen: screen
        )
        apply(configuration: Self.warningWindowConfiguration, to: window)
        window.contentView = NSHostingView(
            rootView: ImmersiveWarningOverlayView(state: warningOverlayState)
        )
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = 1
        }
        return window
    }

    private func warningSpaceChanged() {
        guard !warningWindows.isEmpty else { return }
        showWarningWindows(
            stage: warningOverlayState.stage,
            secondsRemaining: warningOverlayState.secondsRemaining
        )
        noticeCoordinator.activeSpaceChanged()
    }

    private func lockoutSpaceChanged() {
        guard let model = lockoutModel, !lockoutWindows.windows.isEmpty else { return }
        showLockoutWindows(model: model)
    }

    private func showLockoutWindows(model: CurfewAppModel, message _: String = "") {
        let scene = currentLockScene(model: model)
        let displays = RestDisplay.connected
        let connected = Set(displays.map(\.id))
        for id in restDisplayStates.keys where !connected.contains(id) {
            restDisplayStates.removeValue(forKey: id)
            _ = restLifecycle.handle(.removed, for: id)
        }
        lockoutWindows.reconcile(displays: displays) { display in
            let window = OverlayWindowReconciler.makeDaybreakWindow(
                frame: display.frame,
                screen: nil
            )
            window.delegate = restVisibilityObserver
            apply(configuration: Self.lockoutWindowConfiguration, to: window)
            window.contentView = OverlayWindowReconciler.makeRestContentView(
                model: model, display: restPresentation(for: display.id), scene: scene
            )
            return window
        }
        lockoutSpaces.start()
        for window in lockoutWindows.windows.values where !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
        lockoutModel = model
        recoverFromCancelledSleep()
        // Demo captures and the dismissible morning screen keep normal focus.
        // Background acceptance is a demo session that tests the real lock.
        if model.isEnforcingLockout,
           !model.isDemoSession || model.isBackgroundAcceptanceSession {
            lockoutFocus.engage()
            lockoutCoverage.engage()
        } else {
            lockoutFocus.release()
            lockoutCoverage.release()
        }
        reconcileRestVisibility()
    }

    private var lockoutCoverageFacts: LockoutCoverageMonitor.Facts? {
        guard let lockoutModel else { return nil }
        return LockoutCoverageMonitor.Facts(
            mode: lockoutModel.settings.fullScreenLockoutMode,
            isDisplayOwnedBySystem: lockoutModel.restHandoffIsAmbient
                || !restCanReveal || LockoutConsoleSession.isOwnedBySystem,
            panels: lockoutWindows.windows
        )
    }

    private func hideWarningWindows() {
        for window in warningWindows.removeAll() {
            OverlayWindowReconciler.tearDownWindow(window)
        }
        warningOverlayState.stage = .none
        warningOverlayState.secondsRemaining = 0
        warningSpaces.stop()
    }

    /// The lock's shared scene. A new lock starts from the sky the person was
    /// looking at; a morning-only screen or a relaunch mid-lock is settled.
    private func currentLockScene(model: CurfewAppModel) -> LockScene {
        if let lockScene {
            lockScene.relock()
            return lockScene
        }
        let scene = LockScene()
        let now = model.currentTime
        if model.isEnforcingLockout {
            scene.begin(at: now, startingFrame: model.horizonFrame)
        } else {
            scene.settle(at: now)
        }
        lockScene = scene
        return scene
    }

    /// Release fades the scene to the desktop before the windows go, in a
    /// short fade under Reduce Motion. Focus and input return at once.
    private func hideLockoutWindows() {
        lockoutFocus.release()
        lockoutCoverage.release()
        lockoutModel = nil
        if let lockScene, !lockoutWindows.windows.isEmpty {
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            lockScene.release(at: Date(), reduceMotion: reduceMotion)
            lockoutWindows.leave(
                duration: LockSceneTimeline.leavingDuration(reduceMotion: reduceMotion)
            )
        } else {
            lockoutWindows.removeAll()
        }
        lockScene = nil
        restDisplayStates.removeAll()
        restLifecycle = RestDisplayLifecycle()
        lockoutSpaces.stop()
    }
}

extension OverlayCoordinator {
    /// The display's shared presentation. Only the display's first window
    /// waits to be seen; a window made later for another Space joins the lock
    /// already showing instead of replaying its reveal on every Space.
    private func restPresentation(for id: CGDirectDisplayID) -> RestDisplayPresentation {
        if let presentation = restDisplayStates[id] {
            return presentation
        }
        let presentation = RestDisplayPresentation()
        restDisplayStates[id] = presentation
        _ = restLifecycle.handle(.hidden, for: id)
        return presentation
    }

    func restDisplaysHidden() {
        restIsSleeping = true
        restHiddenAt = ProcessInfo.processInfo.systemUptime
        for (id, presentation) in restDisplayStates {
            _ = restLifecycle.handle(.hidden, for: id)
            presentation.isVisible = false
        }
    }

    func restDisplaysWoke() {
        restIsSleeping = false
        for id in restDisplayStates.keys {
            _ = restLifecycle.handle(.wakeObserved, for: id)
        }
        reconcileRestVisibility()
    }

    /// A sleep that is cancelled posts no display-wake notice, which would
    /// leave the lock black and deaf to clicks. A lit display settles it.
    private func recoverFromCancelledSleep() {
        let settling = ProcessInfo.processInfo.systemUptime - restHiddenAt < 5
        guard restIsSleeping, !settling,
              lockoutWindows.windows.keys.contains(where: { CGDisplayIsAsleep($0) == 0 })
        else { return }
        restDisplaysWoke()
    }

    func reconcileRestVisibility() {
        guard restCanReveal else { return }
        for (id, window) in lockoutWindows.windows {
            let awake = CGDisplayIsAsleep(id) == 0
            guard !awake || window.occlusionState.contains(.visible) else { continue }
            if restLifecycle.observeVisibleDisplay(isAwake: awake, for: id) == .begin {
                restDisplayStates[id]?.revealGeneration += 1
            }
            restDisplayStates[id]?.isVisible = restLifecycle.isVisible(for: id)
        }
    }
}
