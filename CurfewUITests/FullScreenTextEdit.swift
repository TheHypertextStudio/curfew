import AppKit
import XCTest

/// TextEdit in its own full-screen Space, which gives a test a second desktop
/// to go to.
@MainActor
enum FullScreenTextEdit {
    static func open() -> XCUIApplication {
        let editor = XCUIApplication(bundleIdentifier: "com.apple.TextEdit")
        editor.launch()
        editor.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(editor.windows.firstMatch.waitForExistence(timeout: 10))
        editor.typeKey("f", modifierFlags: [.command, .control])
        let deadline = Date().addingTimeInterval(15)
        while ScreenWindow.frontLarge()?.owner != "TextEdit", Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        // The window reaches full size before its Space is ready. Going on
        // during that animation would test the desktop instead.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(
            ScreenWindow.frontLarge()?.owner, "TextEdit", "TextEdit never filled the display"
        )
        return editor
    }

    /// XCUIApplication.activate fails the test when Curfew keeps the app behind
    /// it. This asks the way another app would.
    static func activate() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit")
            .forEach { $0.activate() }
    }
}
