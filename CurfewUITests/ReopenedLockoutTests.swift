import XCTest

/// Quits Curfew during a lock, first the ordinary way and then by force, and
/// checks that the screen is covered again as soon as Curfew is back. Runs on
/// the isolated CI Mac; it takes over the screen.
final class ReopenedLockoutTests: XCTestCase {
    private var folder = FileManager.default.temporaryDirectory
    private var report: URL {
        folder.appendingPathComponent("report.json")
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-reopened-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    @MainActor
    func testLockHoldsWhenCurfewIsQuitAndReopened() throws {
        let first = launch(lockDelay: 5)
        defer { first.terminate() }
        XCTAssertTrue(
            waitUntil(timeout: 25) { self.isLocked() && ScreenWindow.curfewCoversDisplay() },
            "The lock never started: \(ScreenWindow.onScreen())"
        )
        let firstProcess = try XCTUnwrap(state()["processIdentifier"] as? Int)

        // An ordinary quit is refused during a lock.
        first.typeKey("q", modifierFlags: .command)
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertNotEqual(first.state, .notRunning, "Command-Q ended Curfew during a lock")
        XCTAssertTrue(ScreenWindow.curfewCoversDisplay())
        attach("curfew-lock-after-quit")

        first.terminate()
        XCTAssertTrue(first.wait(for: .notRunning, timeout: 10))
        XCTAssertFalse(ScreenWindow.curfewCoversDisplay())
        try FileManager.default.removeItem(at: report)

        // This launch's own lock is an hour away, so only the lock stored by
        // the first launch can cover the screen.
        let second = launch(lockDelay: 3600)
        defer { second.terminate() }
        XCTAssertTrue(
            waitUntil(timeout: 25) { self.isLocked() && ScreenWindow.curfewCoversDisplay() },
            "The lock did not come back: \(ScreenWindow.onScreen())"
        )
        XCTAssertNotEqual(state()["processIdentifier"] as? Int, firstProcess)
        RunLoop.current.run(until: Date().addingTimeInterval(5))
        XCTAssertTrue(isLocked())
        XCTAssertTrue(ScreenWindow.curfewCoversDisplay())
        attach("curfew-lock-after-reopening")
    }

    @MainActor
    private func launch(lockDelay: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--background"]
        app.launchEnvironment["CURFEW_DEMO_FIXTURE"] = "1"
        app.launchEnvironment["CURFEW_DEMO_SCENARIO"] = "background-enforcement"
        app.launchEnvironment["CURFEW_ACCEPTANCE_REPORT"] = report.path
        app.launchEnvironment["CURFEW_ACCEPTANCE_LOCK_DELAY"] = String(lockDelay)
        app.launchEnvironment["CURFEW_ACCEPTANCE_LOCK_RECORD"] = folder
            .appendingPathComponent("lock.json").path
        app.launch()
        return app
    }

    private func state() -> [String: Any] {
        guard let data = try? Data(contentsOf: report) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func isLocked() -> Bool {
        state()["phase"] as? String == "locked"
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
