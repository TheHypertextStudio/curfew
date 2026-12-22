import AppKit
import XCTest

/// Runs the real lock against another app's native full-screen Space. Only a
/// live WindowServer decides which Spaces a window reaches, so unit tests
/// cannot prove this. Runs on the isolated CI Mac; it takes over the screen.
final class FullScreenLockoutTests: XCTestCase {
    private struct ScreenWindow {
        let owner: String
        let bounds: CGRect
        let layer: Int
        let alpha: Double
    }

    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "WindowServer",
        "AutomationModeUI"
    ]

    @MainActor
    func testLockCoversAnotherAppsFullScreenSpace() {
        let editor = XCUIApplication(bundleIdentifier: "com.apple.TextEdit")
        editor.launch()
        defer { editor.terminate() }
        editor.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(editor.windows.firstMatch.waitForExistence(timeout: 10))
        editor.typeKey("f", modifierFlags: [.command, .control])
        XCTAssertTrue(
            waitUntil(timeout: 15) { self.frontLargeWindow()?.owner == "TextEdit" },
            "TextEdit never filled the display"
        )
        // The window reaches full size before its Space is ready. Starting the
        // lock during that animation would test the desktop instead.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(frontLargeWindow()?.owner, "TextEdit", "TextEdit left full screen")

        let curfew = XCUIApplication()
        curfew.launchArguments = ["--background"]
        curfew.launchEnvironment["CURFEW_DEMO_FIXTURE"] = "1"
        curfew.launchEnvironment["CURFEW_DEMO_SCENARIO"] = "background-enforcement"
        curfew.launch()
        defer { curfew.terminate() }
        // Launching Curfew may leave the full-screen Space. Return to it, so the
        // lock has to arrive there.
        activateTextEdit()

        XCTAssertTrue(
            waitUntil(timeout: 25) { self.lockIsInFront() },
            "The lock did not cover the full-screen app: \(onScreenWindows())"
        )
        attach("curfew-lock-over-full-screen")

        // Going back to the app during the lock must not uncover it for long.
        activateTextEdit()
        XCTAssertTrue(waitUntil(timeout: 10) { self.lockIsInFront() })
        RunLoop.current.run(until: Date().addingTimeInterval(8))
        XCTAssertTrue(lockIsInFront(), "The lock was lost: \(onScreenWindows())")
        attach("curfew-lock-after-returning-to-app")
    }

    /// XCUIApplication.activate fails the test when the lock keeps the app
    /// behind it, and a slow Mac can lock before the first return to TextEdit.
    /// This asks the way another app would.
    private func activateTextEdit() {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit")
            .forEach { $0.activate() }
    }

    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }

    private func lockIsInFront() -> Bool {
        guard let window = frontLargeWindow() else { return false }
        // Debug builds are named "Curfew Dev".
        return window.owner.hasPrefix("Curfew")
            && window.layer > Int(CGWindowLevelForKey(.screenSaverWindow))
    }

    /// The front window that covers the whole main display.
    private func frontLargeWindow() -> ScreenWindow? {
        let display = CGDisplayBounds(CGMainDisplayID())
        return onScreenWindows().first { window in
            window.layer >= 0 && window.alpha >= 0.1
                && !Self.ignoredOwners.contains(window.owner)
                && window.bounds.contains(display)
        }
    }

    private func onScreenWindows() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(
                owner: entry[kCGWindowOwnerName as String] as? String ?? "",
                bounds: frame,
                layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            )
        }
    }

    @MainActor
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
