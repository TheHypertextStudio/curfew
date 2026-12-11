import AppKit
@testable import Curfew
import SwiftUI
import Testing

@MainActor
struct LockoutWindowReconciliationTests {
    @Test("The native hosting group has a useful accessible name")
    func restHostHasAccessibleName() {
        let host = OverlayWindowReconciler.makeRestHostingView(rootView: Text("A reflection"))
        #expect(host.accessibilityLabel() == "Curfew rest screen")
        #expect(host.accessibilityIdentifier() == "rest-screen")
    }

    @Test("The rest window has a useful accessibility title")
    func restWindowHasAccessibleTitle() {
        let window = OverlayWindowReconciler.makeLockoutWindow(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600), screen: nil
        )
        defer { window.orderOut(nil) }
        #expect(window.title == "Curfew rest screen")
    }

    @Test("The borderless lockout window can become key for text input")
    func lockoutWindowAcceptsKeyboardFocus() {
        let frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = OverlayWindowReconciler.makeLockoutWindow(frame: frame, screen: nil)
        defer { window.orderOut(nil) }

        #expect(window.canBecomeKey)
        #expect(window.canBecomeMain)
    }

    @Test("A lockout tick preserves the existing form view")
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

        OverlayWindowReconciler.reconcileExistingLockoutWindow(window, frame: frame)

        #expect(window.contentView === content)
        #expect(window.frame == frame)
    }
}
