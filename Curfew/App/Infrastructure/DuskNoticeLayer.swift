import AppKit
import CurfewAtmosphere
import CurfewKit
import Observation
import SwiftUI

/// The notice's window. It takes keyboard focus when the person clicks into
/// it, so Tab, Escape and a held Space work, without activating Curfew or
/// pulling them out of a full-screen app.
final class WarningNoticePanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }
}

/// A notice that floats over another app's work must answer the first click;
/// otherwise the click only focuses the panel and a hold never starts.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}

/// The stage's foreground during dusk: the corner notice on every display
/// and every Space the person visits, shown without activating Curfew or
/// taking focus from a full-screen task. Whether it shows is the beat's
/// call; this layer only reports when an early notice steps aside after
/// 20 seconds and when the countdown runs out, so the beat can drop it.
@MainActor
final class DuskNoticeLayer {
    static let windowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: .screenSaver,
        ignoresMouseEvents: false,
        collectionBehavior: [.fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// The notice's width, and its height without an action row.
    static let size = CGSize(width: 420, height: 100)
    /// How far the notice slides as it arrives and leaves.
    static let travel: CGFloat = 8

    private let environment: StageEnvironment
    private var windows: SpaceWindows<CGDirectDisplayID, NSPanel>
    let state = WarningNoticeState()
    private var presentedStage: WarningStage?
    private var scheduledCurfew: Date?
    private var isAttended = false
    private var expiryTask: Task<Void, Never>?
    private var autoDismissTask: Task<Void, Never>?
    /// The person closed the notice, or an early notice stepped aside.
    var onDismiss: (WarningStage) -> Void = { _ in }
    /// The countdown ran out for this curfew.
    var onExpire: (Date) -> Void = { _ in }

    init(environment: StageEnvironment) {
        self.environment = environment
        self.windows = SpaceWindows(isOnActiveSpace: { environment.isOnActiveSpace($0) })
        state.onDismiss = { [weak self] in
            guard let self else { return }
            onDismiss(state.stage)
        }
        state.onAttentionChange = { [weak self] attended in
            self?.attentionChanged(attended)
        }
    }

    /// Displays with a notice on the Space the person is on.
    var shownDisplays: Set<CGDirectDisplayID> {
        Set(windows.keys.filter { id in
            windows.windows(for: id).contains(where: { environment.isOnActiveSpace($0) })
        })
    }

    /// Points the notice's controls at the model. A demo binds them to
    /// nothing, so a capture can never change its isolated settings.
    func bind(to model: CurfewAppModel) {
        guard !model.isDemoSession else {
            state.onOpen = {}
            state.onMoreTime = {}
            state.onCallItADay = {}
            return
        }
        state.onOpen = {
            NSApp.activate(ignoringOtherApps: true)
            (NSApp.delegate as? AppDelegate)?.openMainWindow?()
        }
        state.onMoreTime = { [weak model] in model?.confirmExtensionRequest() }
        state.onCallItADay = { [weak model] in _ = model?.callItADay() }
    }

    func show(_ request: WarningNoticeRequest) {
        state.apply(request)
        let isNewStage = presentedStage != request.stage
        let displays = environment.displays()
        for stale in windows.removeDisplays(except: Set(displays.map(\.id))) {
            stale.orderOut(nil)
        }
        for display in displays {
            for window in windows.windows(for: display.id) {
                let frame = Self.noticeFrame(for: display, window: window)
                if window.frame != frame {
                    window.animator().setFrame(frame, display: true)
                }
            }
            let placed = windows.windowOnActiveSpace(for: display.id) {
                let window = Self.makeWindow(frame: .zero, screen: nil, state: state)
                present(window, at: Self.noticeFrame(for: display, window: window))
                return window
            }
            if isNewStage, !placed.isNew {
                environment.orderFront(placed.window)
            }
        }
        if isNewStage {
            presentedStage = request.stage
            scheduleAutoDismiss()
        }
        if let curfew = request.curfew, curfew != scheduledCurfew {
            scheduleExpiry(curfew: curfew, pinned: request.pinnedNow != nil)
        }
    }

    /// Sends every notice away. Each window fades and slides off on its own,
    /// so a notice shown again meanwhile is a fresh window.
    func hide() {
        expiryTask?.cancel()
        autoDismissTask?.cancel()
        expiryTask = nil
        autoDismissTask = nil
        scheduledCurfew = nil
        presentedStage = nil
        isAttended = false
        for window in windows.removeAll() {
            leave(window)
        }
    }

    /// One display's notice window on one Space, so it slides in with the
    /// Space during a switch (see ``SpaceWindows``). The system never
    /// animates it (the layer fades it in itself), and its panel is opaque,
    /// so nothing behind it is re-sampled mid-transition.
    static func makeWindow(frame: CGRect, screen: NSScreen?, state: WarningNoticeState) -> NSPanel {
        let window = WarningNoticePanel(
            contentRect: frame,
            styleMask: Self.windowConfiguration.styleMask,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.level = Self.windowConfiguration.level
        window.ignoresMouseEvents = Self.windowConfiguration.ignoresMouseEvents
        window.collectionBehavior = Self.windowConfiguration.collectionBehavior
        window.isMovable = Self.windowConfiguration.isMovable
        window.hidesOnDeactivate = Self.windowConfiguration.hidesOnDeactivate
        window.becomesKeyOnlyIfNeeded = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = FirstMouseHostingView(
            rootView: CurfewStageView(layer: .notice(state))
                .frame(width: size.width)
                .fixedSize(horizontal: false, vertical: true)
        )
        return window
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func present(_ window: NSPanel, at frame: CGRect) {
        let reduceMotion = reduceMotion
        window.alphaValue = 0
        window.setFrame(
            reduceMotion ? frame : frame.offsetBy(dx: 0, dy: Self.travel), display: false
        )
        environment.orderFront(window)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.15 : 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrame(frame, display: true)
        }
    }

    private func leave(_ window: NSPanel) {
        let reduceMotion = reduceMotion
        NSAnimationContext.runAnimationGroup { context in
            context.duration = WarningNoticeLifetime.leaveDuration(reduceMotion: reduceMotion)
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0
            if !reduceMotion {
                window.animator().setFrame(
                    window.frame.offsetBy(dx: 0, dy: Self.travel), display: true
                )
            }
        } completionHandler: {
            MainActor.assumeIsolated { window.orderOut(nil) }
        }
    }

    private func attentionChanged(_ attended: Bool) {
        guard isAttended != attended else { return }
        isAttended = attended
        if attended {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        } else {
            scheduleAutoDismiss()
        }
    }

    private func scheduleAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        guard !isAttended, state.pinnedNow == nil,
              let delay = WarningNoticeLifetime.autoDismissDelay(for: state.stage)
        else { return }
        let stage = state.stage
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.onDismiss(stage)
        }
    }

    /// The notice leaves at zero by itself. The lock usually covers it within
    /// the same second, but a late tick or an enforcer standing by must not
    /// leave it frozen at 0:00.
    private func scheduleExpiry(curfew: Date, pinned: Bool) {
        expiryTask?.cancel()
        expiryTask = nil
        scheduledCurfew = curfew
        guard !pinned else { return }
        let start = WarningNoticeLifetime.leaveStart(curfew: curfew, reduceMotion: reduceMotion)
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, start.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.onExpire(curfew)
        }
    }

    private static func noticeFrame(for display: RestDisplay, window: NSPanel) -> CGRect {
        noticeFrame(
            for: display.frame, visibleFrame: display.visibleFrame,
            safeAreaTopInset: display.safeAreaTopInset,
            height: window.contentView?.fittingSize.height ?? size.height
        )
    }

    /// The notice's top-right frame, measured from the whole screen rather
    /// than its visible frame. A full-screen Space has no menu bar, so a
    /// visible-frame anchor jumps up by the menu bar's height on every
    /// switch; this keeps the same clearance below the menu bar or notch on
    /// every Space. The action row makes the notice taller, so `height` is
    /// the window's fitting height and the notice grows downward.
    static func noticeFrame(
        for screenFrame: CGRect, visibleFrame: CGRect, safeAreaTopInset: CGFloat,
        height: CGFloat = size.height
    ) -> CGRect {
        let margin = CurfewSpacing.xLarge
        let menuBarInset = max(24.0, screenFrame.maxY - visibleFrame.maxY, safeAreaTopInset)
        return CGRect(
            x: screenFrame.maxX - size.width - margin,
            y: screenFrame.maxY - menuBarInset - height - margin,
            width: size.width, height: height
        )
    }
}
