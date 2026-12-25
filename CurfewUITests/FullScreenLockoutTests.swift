import XCTest

/// Runs the real lock against another app's native full-screen Space. Only a
/// live WindowServer decides which Spaces a window reaches, so unit tests
/// cannot prove this. Runs on the isolated CI Mac; it takes over the screen.
final class FullScreenLockoutTests: XCTestCase {
    @MainActor
    func testLockCoversAnotherAppsFullScreenSpace() {
        let editor = FullScreenTextEdit.open()
        defer { editor.terminate() }

        let curfew = XCUIApplication()
        curfew.launchArguments = ["--background"]
        curfew.launchEnvironment["CURFEW_DEMO_FIXTURE"] = "1"
        curfew.launchEnvironment["CURFEW_DEMO_SCENARIO"] = "background-enforcement"
        curfew.launch()
        defer { curfew.terminate() }
        // Launching Curfew may leave the full-screen Space. Return to it, so the
        // lock has to arrive there.
        FullScreenTextEdit.activate()

        XCTAssertTrue(
            waitUntil(timeout: 25) { ScreenWindow.curfewCoversDisplay() },
            "The lock did not cover the full-screen app: \(ScreenWindow.onScreen())"
        )
        attach("curfew-lock-over-full-screen")

        // Going back to the app during the lock must not uncover it for long.
        FullScreenTextEdit.activate()
        XCTAssertTrue(waitUntil(timeout: 10) { ScreenWindow.curfewCoversDisplay() })
        RunLoop.current.run(until: Date().addingTimeInterval(8))
        XCTAssertTrue(
            ScreenWindow.curfewCoversDisplay(),
            "The lock was lost: \(ScreenWindow.onScreen())"
        )
        attach("curfew-lock-after-returning-to-app")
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

    @MainActor
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
