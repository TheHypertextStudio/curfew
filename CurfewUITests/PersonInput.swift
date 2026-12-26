import AppKit
import XCTest

/// Keys and clicks sent to the Mac the way a keyboard and mouse send them,
/// addressed to no app.
///
/// XCTest addresses its events to the app under test, which can hide that the
/// app lost the keyboard. It is used only where macOS does not let the test
/// runner post events of its own, and `route` records which one a run used.
@MainActor
struct PersonInput {
    let app: XCUIApplication
    let postsEvents = CGPreflightPostEventAccess()

    var route: String {
        postsEvents ? "posted to the Mac" : "sent through XCTest"
    }

    func type(_ text: String) {
        for character in text {
            if postsEvents {
                postKey(0, text: String(character), down: true)
                postKey(0, text: String(character), down: false)
            } else {
                app.typeKey(String(character), modifierFlags: [])
            }
            pause(0.05)
        }
    }

    /// Clicks the middle of where `element` is drawn.
    func click(_ element: XCUIElement) {
        guard postsEvents else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
            return
        }
        let point = CGPoint(x: element.frame.midX, y: element.frame.midY)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: point, mouseButton: .left
            )?.post(tap: .cghidEventTap)
            pause(0.08)
        }
    }

    /// Presses the middle of `element` and keeps the button down.
    func hold(_ element: XCUIElement, for duration: TimeInterval) {
        guard postsEvents else {
            // `press(forDuration:)` sends a touch, which no Mac window gets.
            let middle = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            middle.click(forDuration: duration, thenDragTo: middle)
            return
        }
        let point = CGPoint(x: element.frame.midX, y: element.frame.midY)
        for (type, wait) in [
            (CGEventType.mouseMoved, 0.08), (.leftMouseDown, duration), (.leftMouseUp, 0.08)
        ] {
            CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: point, mouseButton: .left
            )?.post(tap: .cghidEventTap)
            pause(wait)
        }
    }

    /// XCTest cannot hold a key down, so this needs `postsEvents`.
    func holdEscape(for duration: TimeInterval) {
        let escape: CGKeyCode = 53
        postKey(escape, down: true)
        pause(duration)
        postKey(escape, down: false)
    }

    private func postKey(_ code: CGKeyCode, text: String? = nil, down: Bool) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        if let text {
            let units = Array(text.utf16)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        event?.post(tap: .cghidEventTap)
    }

    private func pause(_ duration: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(duration))
    }
}
