import AppKit
import SwiftUI

@MainActor
extension OverlayCoordinator {
    static func makeRestContentView(
        model: CurfewAppModel, display: RestDisplayPresentation, scene: LockScene
    ) -> NSView {
        makeRestHostingView(
            rootView: RestScreenView(model: model, display: display, scene: scene)
                .curfewTheme(model)
        )
    }

    static func makeRestHostingView<Content: View>(rootView: Content) -> NSHostingView<Content> {
        let host = NSHostingView(rootView: rootView)
        host.setAccessibilityLabel("Curfew rest screen")
        host.setAccessibilityIdentifier("rest-screen")
        return host
    }

    static func makeDaybreakWindow(frame: NSRect, screen: NSScreen?) -> NSWindow {
        let panel = OverlayPanel.make(
            frame: frame,
            configuration: daybreakWindowConfiguration,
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
