import AppKit
@testable import Curfew
import SwiftUI
import Testing

@MainActor
struct DaybreakOverlayReconciliationTests {
    @Test("The native hosting group has a useful accessible name")
    func restHostHasAccessibleName() {
        let host = OverlayWindowReconciler.makeRestHostingView(rootView: Text("A reflection"))
        #expect(host.accessibilityLabel() == "Curfew rest screen")
        #expect(host.accessibilityIdentifier() == "rest-screen")
    }

    @Test("The rest window has a useful accessibility title")
    func restWindowHasAccessibleTitle() {
        let window = OverlayWindowReconciler.makeDaybreakWindow(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600), screen: nil
        )
        defer { window.orderOut(nil) }
        #expect(window.title == "Curfew rest screen")
    }

    @Test("The borderless daybreak window can become key for text input")
    func daybreakWindowAcceptsKeyboardFocus() {
        let frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = OverlayWindowReconciler.makeDaybreakWindow(frame: frame, screen: nil)
        defer { window.orderOut(nil) }

        #expect(window.canBecomeKey)
        #expect(window.canBecomeMain)
    }

    @Test("A daybreak tick preserves the existing form view")
    func existingWindowKeepsContent() {
        let frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let content = NSView(frame: frame)
        window.contentView = content
        defer { window.orderOut(nil) }

        OverlayWindowReconciler.reconcileExistingDaybreakWindow(window, frame: frame)

        #expect(window.contentView === content)
        #expect(window.frame == frame)
    }
}
