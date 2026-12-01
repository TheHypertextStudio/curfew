import AppKit
import SwiftUI

/// Concrete SwiftUI root wrapper for lockout overlay windows so the window's
/// `NSHostingView` is created once and updates reactively through `@Observable`.
struct LockoutOverlayContent: View {
    /// Live app model providing `lockoutMessage`, clock, and override state.
    let model: CurfewAppModel

    var body: some View {
        LockoutScreenView(message: model.lockoutMessage)
            .environment(model)
    }
}

@MainActor
extension OverlayCoordinator {
    /// Stable `CGDirectDisplayID` key for `screen` across `NSScreen.screens`
    /// array rebuilds and sleep/wake cycles.
    static func displayIdentifier(for screen: NSScreen) -> UInt32 {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber {
            return number.uint32Value
        }
        return UInt32(truncatingIfNeeded: ObjectIdentifier(screen).hashValue)
    }

    /// Applies baseline safety flags required for manual lifecycle management.
    static func configureBaseWindowProperties(on window: NSWindow) {
        // Non-controller windows crash under ARC if `close()` releases them.
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
    }

    /// Detaches the SwiftUI hosting view and closes `window` cleanly so its
    /// `CGXWindow` and `CAContext` are released immediately.
    static func tearDownWindow(_ window: NSWindow) {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    /// Removes and tears down windows whose display ID is no longer active.
    static func pruneStaleWindows(
        in windows: inout [UInt32: NSWindow],
        activeDisplayIDs: Set<UInt32>
    ) {
        let staleKeys = windows.keys.filter { !activeDisplayIDs.contains($0) }
        for key in staleKeys {
            if let staleWindow = windows.removeValue(forKey: key) {
                tearDownWindow(staleWindow)
            }
        }
    }

    /// Reconciles an existing warning window in place without replacing its
    /// `NSHostingView`, updating `rootView` only when `opacity` changed.
    static func reconcileWarningWindow(_ window: NSWindow, frame: NSRect, opacity: Double) {
        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
        if let hostingView = window.contentView as? NSHostingView<WarningOverlayView> {
            if hostingView.rootView.opacity != opacity {
                hostingView.rootView = WarningOverlayView(opacity: opacity)
            }
        } else {
            window.contentView = NSHostingView(rootView: WarningOverlayView(opacity: opacity))
        }
        if !window.isVisible {
            window.orderFrontRegardless()
        }
    }

    /// Reconciles an existing lockout window in place without replacing its
    /// `NSHostingView` — `LockoutOverlayContent` observes `model` directly.
    static func reconcileLockoutWindow(_ window: NSWindow, frame: NSRect) {
        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
        if !window.isVisible {
            window.orderFrontRegardless()
        }
    }

    /// Reconciles an existing floating countdown timer window in place without
    /// replacing its `NSHostingView`, updating `rootView` only when minutes move.
    static func reconcileTimerWindow(
        _ window: NSWindow,
        frame: NSRect,
        minutesRemaining: Int
    ) {
        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
        if let hostingView = window.contentView as? NSHostingView<FloatingCountdownTimerView> {
            if hostingView.rootView.minutesRemaining != minutesRemaining {
                hostingView.rootView = FloatingCountdownTimerView(
                    minutesRemaining: minutesRemaining
                )
            }
        } else {
            window.contentView = NSHostingView(
                rootView: FloatingCountdownTimerView(minutesRemaining: minutesRemaining)
            )
        }
        if !window.isVisible {
            window.orderFrontRegardless()
        }
    }
}
