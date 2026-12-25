import AppKit
import SwiftUI

/// Builds and reconciles overlay windows in place, so SwiftUI hosting views
/// survive 1 Hz updates and closed windows release their WindowServer state.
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

    /// Builds one display's covering scene, which draws the stage's beat.
    static func makeRestContentView(
        model: CurfewAppModel, display: DisplayReveal, scene: LockScene,
        presentation: StagePresentation, input: CoveringInput? = nil
    ) -> NSView {
        makeRestHostingView(rootView: CurfewStageView(layer: .scene(
            model: model, display: display, scene: scene, presentation: presentation
        )).environment(\.coveringInput, input))
    }

    /// Hosts `rootView` under the rest screen's accessibility name.
    static func makeRestHostingView<Content: View>(rootView: Content) -> NSHostingView<Content> {
        let host = NSHostingView(rootView: rootView)
        host.setAccessibilityLabel("Curfew rest screen")
        host.setAccessibilityIdentifier("rest-screen")
        return host
    }

    /// Creates a panel that can take the keyboard for the morning form.
    static func makeDaybreakWindow(frame: NSRect, screen: NSScreen?) -> NSWindow {
        let panel = OverlayPanel.make(
            frame: frame,
            configuration: CurfewStage.daybreakWindowConfiguration,
            screen: screen
        )
        panel.title = "Curfew rest screen"
        return panel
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
}
