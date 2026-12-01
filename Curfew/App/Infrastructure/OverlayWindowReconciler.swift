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

/// Borderless `NSWindow` instances are not key-eligible by default. The
/// morning form needs a key window for its text editor and keyboard controls.
private final class DaybreakOverlayWindow: NSWindow {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }
}

/// Reconciles overlay windows in place across displays and ticks so SwiftUI
/// hosting views survive 1 Hz updates without tearing down `WindowServer` state.
@MainActor
enum OverlayWindowReconciler {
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

    /// Creates a key-eligible borderless window for the morning reflection gate.
    static func makeDaybreakWindow(frame: NSRect, screen: NSScreen?) -> NSWindow {
        let window = DaybreakOverlayWindow(
            contentRect: frame,
            styleMask: OverlayCoordinator.daybreakWindowConfiguration.styleMask,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        configureBaseWindowProperties(on: window)
        return window
    }

    /// A tick must not replace the hosting view: its reflection form owns
    /// unsaved answers and text focus in SwiftUI `@State`.
    static func reconcileExistingDaybreakWindow(_ window: NSWindow, frame: NSRect) {
        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
        if !window.isVisible {
            window.orderFrontRegardless()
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
