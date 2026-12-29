import AppKit

/// Stable native display identity and geometry, independent of NSScreen object lifetime.
struct RestDisplay: Equatable {
    let id: CGDirectDisplayID
    let frame: NSRect
    /// The frame without the menu bar and Dock, where the dusk notice anchors.
    var visibleFrame: NSRect
    /// The notch's height on a display that has one.
    var safeAreaTopInset: CGFloat

    init(
        id: CGDirectDisplayID, frame: NSRect, visibleFrame: NSRect? = nil,
        safeAreaTopInset: CGFloat = 0
    ) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.safeAreaTopInset = safeAreaTopInset
    }

    @MainActor
    static var connected: [RestDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber else { return nil }
            return RestDisplay(
                id: number.uint32Value, frame: screen.frame, visibleFrame: screen.visibleFrame,
                safeAreaTopInset: screen.safeAreaInsets.top
            )
        }
    }
}

/// Owns native windows for exactly the attached displays, one per display on
/// each Space the person has visited during the lock (see ``SpaceWindows``).
/// Reconciliation never replaces a live content view, preserving SwiftUI state
/// and text focus.
///
/// Leaving fades every window to the desktop before ordering it out. A lock
/// that returns during the fade gets fresh windows; the departing ones finish
/// fading underneath and go.
@MainActor
final class RestWindowStore {
    /// Fades `window` out over `duration` seconds, then calls `completion`.
    typealias Fade = @MainActor (NSWindow, TimeInterval, @escaping @MainActor () -> Void) -> Void
    /// Morphs `window` down into `target` over `duration` seconds, then calls `completion`.
    typealias MorphLeave = @MainActor (
        NSWindow, RestWindowMorphTarget, TimeInterval, @escaping @MainActor () -> Void
    ) -> Void

    private var spaces: SpaceWindows<CGDirectDisplayID, NSWindow>
    private var departing: [ObjectIdentifier: NSWindow] = [:]
    private let fade: Fade
    private let morphLeave: MorphLeave
    private let isOnActiveSpace: (NSWindow) -> Bool

    /// A window that is not on screen yet counts as on the active Space,
    /// because ordering it in puts it there. That keeps a freshly made window
    /// from being made again before the coordinator shows it.
    init(
        fade: @escaping Fade = RestWindowStore.animateAlpha,
        morphLeave: @escaping MorphLeave = RestWindowTransition.animateLeave,
        isOnActiveSpace: @escaping (NSWindow) -> Bool = { !$0.isVisible || $0.isOnActiveSpace }
    ) {
        self.fade = fade
        self.morphLeave = morphLeave
        self.isOnActiveSpace = isOnActiveSpace
        self.spaces = SpaceWindows(isOnActiveSpace: isOnActiveSpace)
    }

    /// Each display's window on the Space the person is on. A display whose
    /// current Space has no window yet reports its newest one, which reads as
    /// off the active Space, so the coverage monitor still sees the gap.
    var windows: [CGDirectDisplayID: NSWindow] {
        var current: [CGDirectDisplayID: NSWindow] = [:]
        for id in spaces.keys {
            let windows = spaces.windows(for: id)
            current[id] = windows.first(where: isOnActiveSpace) ?? windows.last
        }
        return current
    }

    /// Every Space's windows.
    var allWindows: [NSWindow] {
        spaces.all
    }

    var departingCount: Int {
        departing.count
    }

    static func animateAlpha(
        _ window: NSWindow, duration: TimeInterval, completion: @escaping @MainActor () -> Void
    ) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { completion() }
        }
    }

    /// Fades every window to the desktop (or morphs the display holding
    /// `morphTarget`), then orders each window out.
    func leave(duration: TimeInterval, morphTarget: RestWindowMorphTarget? = nil) {
        for id in spaces.keys {
            for window in spaces.windows(for: id) {
                let key = ObjectIdentifier(window)
                departing[key] = window
                // The lock has been released; the departing scene must not hold input.
                window.ignoresMouseEvents = true
                let complete: @MainActor () -> Void = { [weak self] in
                    window.orderOut(nil)
                    window.alphaValue = 1
                    self?.departing.removeValue(forKey: key)
                }
                if let morphTarget, morphTarget.displayID == id {
                    morphLeave(window, morphTarget, duration, complete)
                } else {
                    fade(window, duration, complete)
                }
            }
        }
        _ = spaces.removeAll()
    }

    /// Fits every window to its display and gives each display a window on
    /// the Space the person is on. `makeWindow` runs only for a display whose
    /// current Space has none yet.
    func reconcile(displays: [RestDisplay], makeWindow: (RestDisplay) -> NSWindow) {
        for window in spaces.removeDisplays(except: Set(displays.map(\.id))) {
            window.orderOut(nil)
        }
        for display in displays {
            for window in spaces.windows(for: display.id) where window.frame != display.frame {
                window.setFrame(display.frame, display: true)
            }
            _ = spaces.windowOnActiveSpace(for: display.id) { makeWindow(display) }
        }
    }

    func removeAll() {
        for window in spaces.removeAll() {
            window.orderOut(nil)
        }
    }
}
