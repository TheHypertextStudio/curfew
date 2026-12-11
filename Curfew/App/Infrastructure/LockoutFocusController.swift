import AppKit

@MainActor
private final class OrdinaryWindowStash {
    private struct WeakWindow {
        weak var window: NSWindow?
    }

    private var hiddenWindows: [WeakWindow] = []

    func hide() {
        let candidates = NSApp.windows.filter {
            $0.isVisible && $0.level == .normal && !($0 is OverlayPanel)
        }
        guard !candidates.isEmpty else { return }
        var known = Set(hiddenWindows.compactMap { $0.window.map(ObjectIdentifier.init) })
        for window in candidates {
            let identifier = ObjectIdentifier(window)
            if !known.contains(identifier) {
                hiddenWindows.append(WeakWindow(window: window))
                known.insert(identifier)
            }
            window.orderOut(nil)
        }
    }

    func restore() {
        for entry in hiddenWindows {
            entry.window?.orderFront(nil)
        }
        hiddenWindows.removeAll()
    }
}

/// Keeps keyboard focus on a covering beat while it is on screen.
///
/// The stage covers every display, but covering is not owning input: without
/// activation, keystrokes still reach the app behind it. While engaged, this
/// activates Curfew, takes focus back when Curfew resigns active or is
/// hidden, and asks the stage to cover a display the moment one is attached.
/// The enforced night (``Hold/lock``) also hides Curfew's ordinary windows and
/// applies kiosk presentation options; Sunrise and the evening carry-over
/// (``Hold/gate``) hold the keyboard without them. It yields while the rest
/// screensaver handoff owns the display. All AppKit effects are injected so
/// tests never touch the running app.
@MainActor
final class LockoutFocusController {
    struct System {
        var activate: () -> Void
        var unhide: () -> Void
        var presentationOptions: () -> NSApplication.PresentationOptions
        var setPresentationOptions: (NSApplication.PresentationOptions) -> Void
        var hideOrdinaryWindows: () -> Void = {}
        var restoreOrdinaryWindows: () -> Void = {}

        static var live: System {
            let stash = OrdinaryWindowStash()
            return System(
                activate: { NSApp.activate() },
                unhide: { NSApp.unhide(nil) },
                presentationOptions: { NSApp.presentationOptions },
                setPresentationOptions: { NSApp.presentationOptions = $0 },
                hideOrdinaryWindows: { stash.hide() },
                restoreOrdinaryWindows: { stash.restore() }
            )
        }
    }

    /// Hides the Dock and menu bar and disables app switching, hiding, the
    /// Apple menu, and Force Quit. Session termination stays available, so
    /// logout, restart, and shutdown still work.
    static let kioskOptions: NSApplication.PresentationOptions = [
        .hideDock, .hideMenuBar, .disableProcessSwitching, .disableHideApplication,
        .disableAppleMenu, .disableForceQuit
    ]

    private let center: NotificationCenter
    private let system: System
    private let onScreensChanged: () -> Void
    private let holdsFocus: () -> Bool
    private var observers: [NSObjectProtocol] = []
    private var restoredOptions: NSApplication.PresentationOptions = []

    enum Hold: Equatable {
        /// The enforced night: kiosk options and ordinary windows hidden.
        case lock
        /// A gate the person completes: the keyboard only.
        case gate
    }

    private(set) var hold: Hold?

    var isEngaged: Bool {
        hold != nil
    }

    init(
        center: NotificationCenter = .default,
        system: System = .live,
        holdsFocus: @escaping () -> Bool = { true },
        onScreensChanged: @escaping () -> Void
    ) {
        self.center = center
        self.system = system
        self.holdsFocus = holdsFocus
        self.onScreensChanged = onScreensChanged
    }

    /// Called when a covering beat first shows. Idempotent for the same
    /// hold; a different hold releases the first.
    func engage(_ hold: Hold = .lock) {
        guard self.hold != hold else { return }
        release()
        self.hold = hold
        if hold == .lock {
            restoredOptions = system.presentationOptions()
            system.hideOrdinaryWindows()
        }
        system.activate()
        if hold == .lock {
            system.setPresentationOptions(Self.kioskOptions)
        }
        observe(NSApplication.didResignActiveNotification) { $0.takeFocus() }
        observe(NSApplication.didHideNotification) {
            $0.system.unhide()
            $0.takeFocus()
        }
        observe(NSApplication.didChangeScreenParametersNotification) { $0.onScreensChanged() }
    }

    /// Called on each frontmost reassertion.
    func reassert() {
        guard isEngaged else { return }
        takeFocus()
    }

    /// Called when the covering beat is gone. After the night it restores the
    /// presentation options that were in effect before it engaged and
    /// surfaces any ordinary windows that were hidden when lockout started.
    func release() {
        guard let released = hold else { return }
        hold = nil
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        if released == .lock {
            system.setPresentationOptions(restoredOptions)
            system.restoreOrdinaryWindows()
        }
    }

    /// Yields while the rest screensaver owns the display.
    private func takeFocus() {
        guard holdsFocus() else { return }
        system.activate()
    }

    private func observe(
        _ name: Notification.Name,
        _ handler: @escaping (LockoutFocusController) -> Void
    ) {
        // AppKit posts these on the main thread; a nil queue runs the handler
        // synchronously there.
        observers
            .append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isEngaged else { return }
                    handler(self)
                }
            })
    }
}
