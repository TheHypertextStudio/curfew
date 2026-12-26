import XCTest

/// Every setup screen in the real app, in order, the way a person meets them.
/// The demo fixture trusts Accessibility and never arms enforcement, so the
/// walk passes the commit without locking this Mac.
@MainActor
extension StateReviewTests {
    func testSetupWalkthrough() {
        let app = launch("getting-started", appearance: "dark")
        let window = app.windows.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "getting-started"
        )).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        SetupWalkthrough.skipOpening(in: app)
        settleAndCheck(window, name: "setup-01-account")

        app.buttons["Use on this Mac only"].click()
        walk(app, window, title: "When should this Mac be locked?", name: "setup-02-schedule")
        app.descendants(matching: .any)["Later on weekends"].firstMatch.click()
        settleAndCheck(window, name: "setup-03-schedule-weekends")
        app.buttons["Use this schedule"].click()

        walk(app, window, title: "What should Curfew ask you?", name: "setup-04-questions")
        app.descendants(matching: .any)["Work"].firstMatch.click()
        settleAndCheck(window, name: "setup-05-questions-work")
        app.buttons["Continue"].click()
        walk(app, window, title: "Let Curfew lock this Mac.", name: "setup-06-permission")
        app.buttons["Continue"].click()

        walk(app, window, title: "When should warnings start?", name: "setup-07-warnings")
        app.buttons["Continue"].click()
        walk(app, window, title: "Stay locked after a restart.", name: "setup-08-restart")
        app.buttons["Continue"].click()
        walk(app, window, title: "Start work blocks from your tools.", name: "setup-09-tools")
        app.buttons["Continue"].click()
        XCTAssertTrue(app.buttons["Open Curfew"].waitForExistence(timeout: 8))
        settleAndCheck(window, name: "setup-10-ready")
        app.terminate()
    }

    private func walk(_ app: XCUIApplication, _ window: XCUIElement, title: String, name: String) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8), title)
        settleAndCheck(window, name: name)
    }

    /// Screens arrive with the sky; wait for the move to finish before the shot.
    private func settleAndCheck(_ window: XCUIElement, name: String) {
        Thread.sleep(forTimeInterval: 2.5)
        assertUnclipped(window, name: name)
    }
}
