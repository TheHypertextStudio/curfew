import AppKit
import CurfewAtmosphere
import CurfewKit
import OSLog

/// The stage's foreground during the covering beats: the night, Sunrise and
/// the evening carried past the unlock. One opaque window per display per
/// Space, all sharing one scene, holding keyboard and mouse while it shows.
///
/// A window shows its scene exactly when its display is awake. That is read
/// from the display on every render and every stage check, never remembered
/// from a sleep, wake or session notice, because macOS does not promise to send
/// the notice that would end a remembered "hidden" state. The guarantee: no
/// covering window sits on an awake display without its scene for longer than
/// one stage check.
@MainActor
final class CoveringLayer {
    private let environment: StageEnvironment
    private let windows: RestWindowStore
    /// The scene every covering window shares, from the first window until
    /// the windows have faded away.
    private(set) var scene: LockScene?
    private var displayStates: [CGDirectDisplayID: DisplayReveal] = [:]
    private(set) var beat: CurfewBeat = .offstage
    /// The beat the windows draw. It keeps the last covering beat while the
    /// windows fade, so the scene leaves as itself.
    let stagePresentation = StagePresentation()
    private weak var model: CurfewAppModel?
    private lazy var visibilityObserver = RestWindowVisibilityObserver { [weak self] in
        self?.reconcileVisibility()
        self?.coverage.environmentChanged()
    }

    private lazy var focus = LockoutFocusController(
        center: environment.focusCenter,
        system: environment.focus,
        holdsFocus: { [weak self] in self?.canHoldKeyboard == true },
        onScreensChanged: { [weak self] in self?.onScreensChanged() }
    )
    private lazy var coverage = LockoutCoverageMonitor(
        system: environment.coverage,
        workspaceCenter: environment.workspaceCenter,
        facts: { [weak self] in self?.coverageFacts },
        onDecision: { [weak self] in self?.model?.recordAuditLockoutCoverage($0) }
    )
    /// Asks the stage to render again after the displays change.
    var onScreensChanged: () -> Void = {}

    init(environment: StageEnvironment) {
        self.environment = environment
        self.windows = RestWindowStore(
            fade: environment.fade,
            isOnActiveSpace: environment.isOnActiveSpace
        )
    }

    /// Each display's window on the Space the person is on.
    var currentWindows: [CGDirectDisplayID: NSWindow] {
        windows.windows
    }

    var focusHold: LockoutFocusController.Hold? {
        focus.hold
    }

    func isRevealed(_ id: CGDirectDisplayID) -> Bool {
        displayStates[id]?.isVisible ?? false
    }

    private var canHoldKeyboard: Bool {
        !beat.isAmbient
            && !environment.isSessionOwnedBySystem()
            && environment.displays().contains { environment.isDisplayAwake($0.id) }
    }

    var hasKeyWindow: Bool {
        windows.windows.values.contains(where: environment.isKey)
    }

    func show(_ beat: CurfewBeat, model: CurfewAppModel) {
        self.beat = beat
        self.model = model
        if stagePresentation.beat != beat {
            stagePresentation.beat = beat
        }
        let scene = currentScene(model: model)
        let displays = environment.displays()
        let connected = Set(displays.map(\.id))
        for id in displayStates.keys where !connected.contains(id) {
            displayStates.removeValue(forKey: id)
        }
        windows.reconcile(displays: displays) { display in
            let window = OverlayWindowReconciler.makeDaybreakWindow(
                frame: display.frame,
                screen: nil
            )
            window.delegate = visibilityObserver
            CurfewStage.apply(configuration: CurfewStage.lockoutWindowConfiguration, to: window)
            window.contentView = OverlayWindowReconciler.makeRestContentView(
                model: model, display: presentation(for: display.id), scene: scene,
                presentation: stagePresentation
            )
            return window
        }
        for window in windows.windows.values where !environment.isOnScreen(window) {
            environment.orderFront(window)
        }
        engageInput(for: beat, model: model)
        reconcileVisibility()
    }

    /// Release fades the scene to the desktop before the windows go, in a
    /// short fade under Reduce Motion. Focus and input return at once.
    func hide() {
        focus.release()
        coverage.release()
        model = nil
        beat = .offstage
        if let scene, !windows.windows.isEmpty {
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            scene.release(at: Date(), reduceMotion: reduceMotion)
            windows.leave(duration: LockSceneTimeline.leavingDuration(reduceMotion: reduceMotion))
        } else {
            windows.removeAll()
        }
        scene = nil
        displayStates.removeAll()
    }

    /// Restore the covering windows' order without replacing their content.
    func reassertFrontmost() {
        for window in windows.windows.values {
            environment.orderFront(window)
        }
        focus.reassert()
    }

    /// Hands the keyboard to the covering window on the first display.
    func takeKeyboard() {
        focus.reassert()
        let first = environment.displays().first.flatMap { windows.windows[$0.id] }
        if let window = first ?? windows.windows.values.first {
            environment.makeKey(window)
        }
    }

    /// Activates Curfew and makes the covering window key while a beat
    /// needs input. The night also takes kiosk options; Sunrise and the
    /// evening hold the keyboard without them. Demo captures keep normal
    /// focus, except the background acceptance demo that tests the real lock.
    private func engageInput(for beat: CurfewBeat, model: CurfewAppModel) {
        let hold = Self.focusHold(
            for: beat, isDemo: model.isDemoSession,
            isAcceptance: model.isBackgroundAcceptanceSession
        )
        if let hold {
            focus.engage(hold)
            if canHoldKeyboard, !hasKeyWindow {
                takeKeyboard()
            }
        } else {
            focus.release()
        }
        if hold == .lock {
            coverage.engage()
        } else {
            coverage.release()
        }
    }

    static func focusHold(
        for beat: CurfewBeat, isDemo: Bool, isAcceptance: Bool
    ) -> LockoutFocusController.Hold? {
        guard beat.isCovering, !isDemo || isAcceptance else { return nil }
        return beat.scene.isCurfew ? .lock : .gate
    }

    private var coverageFacts: LockoutCoverageMonitor.Facts? {
        guard let model else { return nil }
        return LockoutCoverageMonitor.Facts(
            mode: model.settings.fullScreenLockoutMode,
            isDisplayOwnedBySystem: beat.isAmbient
                || !windows.windows.keys.contains(where: environment.isDisplayAwake)
                || environment.isSessionOwnedBySystem(),
            panels: windows.windows
        )
    }

    /// The covering scene. A new night starts from the sky the person was
    /// looking at; Sunrise, the evening carry-over and a relaunch mid-lock
    /// are settled.
    private func currentScene(model: CurfewAppModel) -> LockScene {
        if let scene {
            scene.relock()
            return scene
        }
        let scene = LockScene()
        let now = model.currentTime
        if beat.scene.isCurfew {
            scene.begin(at: now, startingFrame: model.horizonFrame)
        } else {
            scene.settle(at: now)
        }
        self.scene = scene
        return scene
    }
}

extension CoveringLayer {
    /// The display's shared presentation. Only the display's first window
    /// waits to be seen; a window made later for another Space joins the
    /// scene already showing instead of replaying its reveal on every Space.
    private func presentation(for id: CGDirectDisplayID) -> DisplayReveal {
        if let presentation = displayStates[id] {
            return presentation
        }
        let presentation = DisplayReveal()
        displayStates[id] = presentation
        return presentation
    }

    /// Sleep, wake and session notices only prompt a fresh read; none of them
    /// is remembered.
    func sessionResigned() {
        reconcileVisibility()
    }

    func sessionActivated() {
        reconcileVisibility()
    }

    func displaysHidden() {
        reconcileVisibility()
    }

    func displaysWoke() {
        reconcileVisibility()
    }

    /// Each display shows its scene while it is awake, and plays the arrival
    /// again each time it comes back from being dark.
    func reconcileVisibility() {
        for (id, presentation) in displayStates {
            let visible = windows.windows[id] != nil && environment.isDisplayAwake(id)
            if visible, !presentation.isVisible {
                presentation.revealGeneration += 1
            }
            if presentation.isVisible != visible {
                presentation.isVisible = visible
            }
        }
    }

    func environmentChanged() {
        coverage.environmentChanged()
    }
}

let stageLogger = Logger(subsystem: "studio.hypertext.curfew", category: "stage")
