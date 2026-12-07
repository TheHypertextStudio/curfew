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

/// Keeps keyboard focus on the lockout while it is enforced.
///
/// The overlay covers every display, but covering is not owning input: without
/// activation, keystrokes still reach the app behind it. While engaged, this
/// hides Curfew's ordinary windows, activates Curfew, applies kiosk
/// presentation options, takes focus back when Curfew resigns active or is
/// hidden, and asks the overlay to cover a display the moment one is attached.
/// It yields while the rest screensaver handoff owns the display. All AppKit
/// effects are injected so tests never touch the running app.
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
    private(set) var isEngaged = false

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

    /// Called when the lockout first shows. Idempotent.
    func engage() {
        guard !isEngaged else { return }
        isEngaged = true
        restoredOptions = system.presentationOptions()
        system.hideOrdinaryWindows()
        system.activate()
        system.setPresentationOptions(Self.kioskOptions)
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

    /// Called when the lockout is gone. Restores the presentation options that
    /// were in effect before it engaged and surfaces any ordinary windows that
    /// were hidden when lockout started.
    func release() {
        guard isEngaged else { return }
        isEngaged = false
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        system.setPresentationOptions(restoredOptions)
        system.restoreOrdinaryWindows()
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
