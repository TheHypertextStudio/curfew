import AppKit
import CurfewAtmosphere
import CurfewKit
import Observation
import OSLog

/// Value type that captures the window-level properties applied to all
/// stage windows of a given kind, used both when a window is made and when
/// its frame is updated.
struct OverlayWindowConfiguration: Equatable {
    /// Window style flags. Stage windows use `.borderless` so no title bar appears.
    var styleMask: NSWindow.StyleMask

    /// Drawing priority. Dusk and covering windows both appear above
    /// full-screen apps; input policy differs between the two.
    var level: NSWindow.Level

    /// When `true` the window is transparent to mouse input. The dusk dim
    /// passes clicks through; covering windows capture them.
    var ignoresMouseEvents: Bool

    /// Keeps the window over full-screen apps. Stage windows never join every
    /// Space; each Space gets its own window (see ``SpaceWindows``).
    var collectionBehavior: NSWindow.CollectionBehavior

    /// Always `false`: stage windows stay put.
    var isMovable: Bool

    /// Always `false`: stage windows must not vanish when another app is focused.
    var hidesOnDeactivate: Bool

    /// Always `false`: stage windows must not vanish when Curfew is hidden.
    var canHide = false
}

/// The one surface Curfew draws over the desktop. It renders the model's
/// ``CurfewBeat`` and nothing else: the dusk backdrop and notice, or the
/// covering scene of the night, Sunrise and the evening carry-over, on every
/// display and Space.
///
/// The stage observes the beat, so any change renders whoever caused it: a
/// tick, a reflection saved while disarmed, or a schedule change while helper
/// maintenance pauses the tick. After every render, and every second while
/// anything is on stage, it compares a ``StageReport`` of its windows with
/// what the beat requires and repairs the difference.
@MainActor
final class CurfewStage {
    /// Whether this process must not put stage windows on screen.
    ///
    /// True in a unit-test host, and false everywhere else, including the
    /// Debug demo-capture launch, which exists to photograph these windows
    /// and opts in through `CURFEW_DEMO_FIXTURE=1`. The exemption cannot
    /// weaken the unit suite (which sets no such variable) or a Release build
    /// (where the demo machinery is not compiled).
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

    let environment: StageEnvironment
    private let backdrop: DuskBackdropLayer
    private let notice: DuskNoticeLayer
    private let covering: CoveringLayer

    /// The beat the covering windows draw, which outlasts the beat while
    /// they fade.
    var coveringPresentation: StagePresentation {
        covering.stagePresentation
    }

    /// Each display's covering window on the Space the person is on.
    var coveringWindows: [CGDirectDisplayID: NSWindow] {
        covering.currentWindows
    }

    private weak var model: CurfewAppModel?
    private(set) var renderedBeat: CurfewBeat = .offstage
    /// Recovery attempts since the stage last matched its beat.
    private(set) var repairAttempts = 0
    private var checkTimer: Timer?
    private lazy var spaces = ActiveSpaceObserver { [weak self] in
        self?.spaceChanged()
    }

    init(environment: StageEnvironment? = nil) {
        let environment = environment ?? .live
        self.environment = environment
        self.backdrop = DuskBackdropLayer(environment: environment)
        self.notice = DuskNoticeLayer(environment: environment)
        self.covering = CoveringLayer(environment: environment)
        covering.onScreensChanged = { [weak self] in
            guard let self else { return }
            rerender()
            covering.environmentChanged()
        }
    }

    /// Follows `model.beat` from now on: renders it, and renders again each
    /// time anything it is built from changes. Following the model it
    /// already follows renders its beat now, for a caller that must see the
    /// windows in place before its next step, as the tick does before it
    /// swallows shortcuts.
    func follow(_ model: CurfewAppModel) {
        guard environment.presentsWindows else { return }
        guard self.model !== model else {
            let beat = model.beat
            if beat != renderedBeat {
                render(beat)
            }
            return
        }
        observe(model)
    }

    private func observe(_ model: CurfewAppModel) {
        self.model = model
        notice.bind(to: model)
        notice.onDismiss = { [weak model] in model?.dismissWarningNotice($0) }
        notice.onExpire = { [weak model] in model?.expireWarningNotice(curfew: $0) }
        track()
    }

    private func track() {
        guard let model else { return }
        let beat = withObservationTracking {
            model.beat
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.track() }
        }
        if beat != renderedBeat {
            render(beat)
        }
    }

    /// Puts `beat` on screen and checks the result. Rendering the beat that
    /// is already on stage only refreshes it.
    func render(_ beat: CurfewBeat) {
        if beat.logName != renderedBeat.logName {
            stageLogger.notice("Stage shows \(beat.logName, privacy: .public)")
        }
        renderedBeat = beat
        guard environment.presentsWindows, model != nil else { return }
        apply(beat)
        check()
    }

    private func refresh() {
        guard let model else { return }
        render(model.beat)
    }

    private func apply(_ beat: CurfewBeat) {
        guard let model else { return }
        if !beat.isDusk {
            model.resetWarningNotice()
        }
        switch beat.scene {
        case .offstage:
            backdrop.hide()
            notice.hide()
            covering.hide()
        case .dusk(let dusk):
            covering.hide()
            backdrop.show(dusk, pinnedNow: model.isDemoSession ? model.currentTime : nil)
            if let request = dusk.notice {
                notice.show(request)
            } else {
                notice.hide()
            }
        case .curfew, .sunrise, .evening, .ambient:
            backdrop.hide()
            notice.hide()
            covering.show(beat, model: model)
        }
        observeSpaces(beat)
    }

    /// What is on screen now.
    var report: StageReport {
        let displays = environment.displays().map(\.id)
        let backdrops = backdrop.coveredDisplays
        let notices = notice.shownDisplays
        let windows = covering.currentWindows
        var report = StageReport(
            mode: renderedBeat.windowMode, displays: [:],
            hasKeyCoveringWindow: covering.hasKeyWindow
        )
        for id in displays {
            let window = windows[id].flatMap { environment.isOnActiveSpace($0) ? $0 : nil }
            report.displays[id] = StageReport.Display(
                backdrop: backdrops.contains(id), notice: notices.contains(id),
                covering: window.map(environment.isOnScreen) ?? false,
                revealed: window != nil && covering.isRevealed(id)
            )
        }
        return report
    }

    /// What the rendered beat requires.
    var expectedReport: StageReport {
        let displays = environment.displays().map(\.id)
        let canTakeKeyboard = !renderedBeat.isAmbient
            && !environment.isSessionOwnedBySystem()
            && displays.contains(where: environment.isDisplayAwake)
        let holdsFocus = canTakeKeyboard && CoveringLayer.focusHold(
            for: renderedBeat, isDemo: model?.isDemoSession ?? false,
            isAcceptance: model?.isBackgroundAcceptanceSession ?? false
        ) != nil
        return StageReport.expected(
            for: renderedBeat, displays: displays,
            holdsFocus: holdsFocus,
            canReveal: { [environment] in environment.isDisplayAwake($0) }
        )
    }

    /// Compares the windows with the beat and repairs any difference: a
    /// missing or extra window renders again, a black display is revealed,
    /// and a covering beat without the keyboard takes it back.
    func check() {
        guard environment.presentsWindows, model != nil else { return }
        covering.closeOwnDialogs()
        covering.logInput()
        covering.restoreTyping()
        let expected = expectedReport
        let repairs = report.repairs(toward: expected)
        guard !repairs.isEmpty else {
            repairAttempts = 0
            scheduleCheck()
            return
        }
        repairAttempts += 1
        let attempt = repairAttempts
        stageLogger.fault("Stage differs from its beat; repair \(attempt, privacy: .public)")
        for repair in repairs {
            switch repair {
            case .render:
                apply(renderedBeat)
            case .reveal:
                covering.reconcileVisibility()
            case .focus:
                covering.takeKeyboard()
            }
        }
        scheduleCheck()
    }

    private func rerender() {
        refresh()
    }

    /// Checks again in a second while anything is on stage, so a stage that
    /// failed to take the keyboard or stayed black keeps recovering even if
    /// no tick runs.
    private func scheduleCheck() {
        checkTimer?.invalidate()
        checkTimer = nil
        guard environment.observesSystem, renderedBeat != .offstage else { return }
        // A timer, because a task waits on the main queue, and that queue
        // stands still while an alert that was opened from it is up.
        let timer = Timer(timeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        checkTimer = timer
    }

    private func observeSpaces(_ beat: CurfewBeat) {
        guard environment.observesSystem else { return }
        if beat == .offstage {
            spaces.stop()
        } else {
            spaces.start()
        }
    }

    /// A Space the person has not visited has no stage window yet; this adds
    /// one as soon as the slide lands.
    private func spaceChanged() {
        guard renderedBeat != .offstage else { return }
        rerender()
    }
}

/// The entry points the model's sleep, wake and session observers call.
extension CurfewStage {
    func restSessionResigned() {
        covering.sessionResigned()
    }

    func restSessionActivated() {
        covering.sessionActivated()
        if renderedBeat != .offstage {
            refresh()
        }
    }

    func restDisplaysHidden() {
        covering.displaysHidden()
    }

    func restDisplaysWoke() {
        covering.displaysWoke()
        if renderedBeat != .offstage {
            refresh()
        }
    }

    func reconcileRestVisibility() {
        covering.reconcileVisibility()
    }

    /// Restore the covering windows without replacing their content.
    func reassertLockoutFrontmost() {
        covering.reassertFrontmost()
    }
}
