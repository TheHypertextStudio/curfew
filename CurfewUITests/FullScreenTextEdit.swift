import AppKit
import XCTest

/// TextEdit in its own full-screen Space, which gives a test a second desktop
/// to go to.
@MainActor
enum FullScreenTextEdit {
    static func open() -> XCUIApplication {
        let editor = XCUIApplication(bundleIdentifier: "com.apple.TextEdit")
        // Without this, TextEdit can reopen a full-screen window from an
        // earlier test, and the keys below would take it out of full screen.
        editor.launchArguments = ["-ApplePersistenceIgnoreState", "YES"]
        editor.launch()
        editor.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(editor.windows.firstMatch.waitForExistence(timeout: 10))
        editor.typeKey("f", modifierFlags: [.command, .control])
        let deadline = Date().addingTimeInterval(15)
        while !fillsDisplay(), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        // The window reaches full size before its Space is ready. Going on
        // during that animation would test the desktop instead.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertTrue(
            fillsDisplay(), "TextEdit never filled the display: \(ScreenWindow.onScreen())"
        )
        return editor
    }

    /// The Dock and the menu bar keep windows above a full-screen app, so this
    /// looks for TextEdit's own window rather than the front one.
    private static func fillsDisplay() -> Bool {
        let display = CGDisplayBounds(CGMainDisplayID())
        return ScreenWindow.onScreen().contains {
            $0.owner == "TextEdit" && $0.bounds.width >= display.width
                && $0.bounds.maxY >= display.maxY && $0.bounds.minY < 60
        }
    }

    /// XCUIApplication.activate fails the test when Curfew keeps the app behind
    /// it. This asks the way another app would.
    static func activate() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit")
            .forEach { $0.activate() }
    }
}
