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
    private lazy var visibilityObserver = RestWindowVisibilityObserver(
        reconcile: { [weak self] in
            self?.reconcileVisibility()
            self?.coverage.environmentChanged()
        },
        becameKey: { [weak self] in
            self?.focusField(in: $0)
            self?.gateLog?.becameKey()
        },
        resignedKey: { [weak self] in self?.gateLog?.resignedKey() }
    )
    private lazy var inputLog = CoveringInputLog(
        state: { [weak self] in self?.inputState ?? CoveringInputLog.State() },
        otherWindows: environment.otherWindows, write: environment.logInput
    )
    /// The window whose field was last given the keyboard.
    private weak var typingWindow: NSWindow?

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
            morphLeave: environment.morphLeave,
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
        let wasCovering = self.beat.isCovering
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
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let arriveTarget: RestWindowMorphTarget? = (
            !wasCovering && beat.scene.isCurfew && model.activeWorkspaceSection == .today
        ) ? environment.mainWindowMorphTarget(reduceMotion) : nil
        // A window made while another is being typed in waits its turn.
        let keyboardIsTaken = hasKeyWindow
        var arrivingWindows: [(NSWindow, RestWindowMorphTarget)] = []
        windows.reconcile(displays: displays) { display in
            let window = OverlayWindowReconciler.makeDaybreakWindow(
                frame: display.frame,
                screen: nil
            )
            window.delegate = visibilityObserver
            (window as? OverlayPanel)?.escapeHold = EscapeHold(
                isAvailable: { [weak self] in self?.focus.hold == .gate },
                onHeld: { [weak self] in self?.leaveGate() }
            )
            if keyboardIsTaken {
                (window as? OverlayPanel)?.input.yieldKeyboard()
            }
            CurfewStage.apply(configuration: CurfewStage.lockoutWindowConfiguration, to: window)
            window.contentView = OverlayWindowReconciler.makeRestContentView(
                model: model, display: presentation(for: display.id), scene: scene,
                presentation: stagePresentation, input: (window as? OverlayPanel)?.input
            )
            if let arriveTarget, arriveTarget.displayID == display.id {
                arrivingWindows.append((window, arriveTarget))
            }
            return window
        }
        for window in windows.windows.values where !environment.isOnScreen(window) {
            environment.orderFront(window)
        }
        for (window, target) in arrivingWindows {
            environment.morphArrive(window, target, RestWindowTransition.arriveDuration)
        }
        engageInput(for: beat, model: model)
        reconcileVisibility()
        logInput()
    }

    /// Release fades the scene to the desktop before the windows go, in a
    /// short fade under Reduce Motion. Focus and input return at once.
    func hide() {
        let isShowingToday = model?.activeWorkspaceSection == .today
        focus.release()
        coverage.release()
        model = nil
        beat = .offstage
        logInput()
        if let scene, !windows.windows.isEmpty {
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let morphTarget = isShowingToday
                ? environment.mainWindowMorphTarget(reduceMotion) : nil
            scene.release(at: Date(), reduceMotion: reduceMotion)
            windows.leave(
                duration: LockSceneTimeline.leavingDuration(reduceMotion: reduceMotion),
                morphTarget: morphTarget
            )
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
            focusField(in: window)
        }
    }

    /// Names `window` as the one covering window that takes typing, and
    /// focuses its field unless one is already being typed in.
    private func focusField(in window: NSWindow) {
        guard !beat.isAmbient, windows.allWindows.contains(where: { $0 === window }) else { return }
        for other in windows.allWindows where other !== window {
            (other as? OverlayPanel)?.input.yieldKeyboard()
        }
        typingWindow = window
        (window as? OverlayPanel)?.input.takeKeyboard(
            isTyping: window.firstResponder is NSTextView
        )
    }

    /// Another Curfew window, or SwiftUI itself, can take the field's focus
    /// while the covering window keeps the keyboard, and then nothing reports
    /// a change. The regular check gives the focus back. A control reached
    /// with Tab or VoiceOver has the focus itself and is left alone.
    func restoreTyping() {
        let acceptsTyping = focus.hold == .gate || (focus.hold == .lock && beat.panel != .none)
        guard acceptsTyping, canHoldKeyboard, asksForWords,
              let key = windows.windows.values.first(where: environment.isKey),
              key.firstResponder == nil || key.firstResponder === key else { return }
        focusField(in: key)
    }

    /// Whether the active covering surface waits for typed words.
    private var asksForWords: Bool {
        guard let model else { return false }
        if beat.isSunrise {
            return model.currentSunrisePage?.prompt?.kind == .text
        }
        if beat.panel == .overrideComposer {
            return true
        }
        return (beat.isEvening || beat.panel == .eveningReflection)
            && model.reflectionState.eveningDraft.prompts.contains { $0.kind == .text }
    }

    /// Escape was held on a gate. The night has its own way out, the override.
    private func leaveGate() {
        guard focus.hold == .gate, let model else { return }
        stageLogger.notice("Escape held; leaving the gate")
        model.leaveGate()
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
            if canHoldKeyboard {
                if !hasKeyWindow {
                    takeKeyboard()
                } else if let key = windows.windows.values.first(where: environment.isKey),
                          key !== typingWindow {
                    focusField(in: key)
                }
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
        // Force a fresh reveal on wake even when willSleep fires before
        // CGDisplayIsAsleep flips true, preventing a stale pre-sleep frame.
        for presentation in displayStates.values {
            presentation.isVisible = false
        }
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

extension CoveringLayer {
    /// A dialog of Curfew's own is hidden behind the covering windows, so
    /// nobody can answer it, and it would keep every key and click from them.
    func closeOwnDialogs() {
        guard focus.hold != nil else { return }
        environment.closeOwnDialogs()
    }

    /// The log while a gate shows. The night and the screen saver are not
    /// logged: nobody answers a question there.
    private var gateLog: CoveringInputLog? {
        beat.isSunrise || beat.isEvening ? inputLog : nil
    }

    /// Records what the gate's windows received since the last look.
    func logInput() {
        let log = gateLog
        for window in windows.allWindows {
            (window as? OverlayPanel)?.inputLog = log
        }
        if let log {
            log.update()
        } else {
            inputLog.reset()
        }
    }

    private var inputState: CoveringInputLog.State {
        let key = windows.windows.first { environment.isKey($0.value) }
        let responder: CoveringInputLog.Responder = switch key?.value.firstResponder {
        case nil: .none
        case is NSTextView: .textField
        case let responder where responder === key?.value: .none
        default: .other
        }
        return CoveringInputLog.State(
            isActive: environment.isAppActive(), keyDisplay: key?.key, responder: responder,
            frontmostApp: environment.frontmostApp()
        )
    }
}

let stageLogger = Logger(subsystem: "studio.hypertext.curfew", category: "stage")
