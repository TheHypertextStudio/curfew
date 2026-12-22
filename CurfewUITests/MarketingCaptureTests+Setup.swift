import XCTest

/// Every setup screen in the real app, in order, the way a person meets them.
/// The demo fixture trusts Accessibility and never arms enforcement, so the
/// walk passes the commit without locking this Mac.
@MainActor
extension MarketingCaptureTests {
    func testCaptureSetupWalkthrough() {
        let app = launch("getting-started", appearance: "dark")
        let window = app.windows.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "getting-started"
        )).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Sign in to Curfew"].waitForExistence(timeout: 8))
        settleAndAttach(window, name: "setup-01-account")

        app.buttons["Use on this Mac only"].click()
        XCTAssertTrue(app.buttons["Get started"].waitForExistence(timeout: 30))
        settleAndAttach(window, name: "setup-02-welcome")
        app.buttons["Get started"].click()

        walk(app, window, title: "What Curfew does", name: "setup-03-pitch")
        app.buttons["Continue"].click()
        walk(app, window, title: "When should your day end?", name: "setup-04-bedtime")
        app.descendants(matching: .any)["Later on weekends"].firstMatch.click()
        settleAndAttach(window, name: "setup-05-bedtime-weekends")
        app.buttons["Use this schedule"].click()

        walk(app, window, title: "At curfew, a few questions.", name: "setup-06-questions")
        app.descendants(matching: .any)["Work"].firstMatch.click()
        settleAndAttach(window, name: "setup-07-questions-work")
        app.buttons["Continue"].click()
        walk(app, window, title: "When should your day start?", name: "setup-08-sunrise")
        app.buttons["Continue"].click()
        walk(app, window, title: "Let Curfew lock this Mac.", name: "setup-09-permission")
        app.buttons["Continue"].click()

        walk(app, window, title: "When should warnings start?", name: "setup-10-warnings")
        app.buttons["Continue"].click()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 8))
        settleAndAttach(window, name: "setup-11-helper-and-notifications")
        app.buttons["Continue"].click()
        walk(app, window, title: "Start work blocks from your tools", name: "setup-12-integrations")
        app.buttons["Continue"].click()
        walk(app, window, title: "Keep Curfew running", name: "setup-13-keep-running")
        app.buttons["Continue"].click()
        XCTAssertTrue(app.buttons["Open Curfew"].waitForExistence(timeout: 8))
        settleAndAttach(window, name: "setup-14-ready")
        app.terminate()
    }

    private func walk(_ app: XCUIApplication, _ window: XCUIElement, title: String, name: String) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8), title)
        settleAndAttach(window, name: name)
    }

    /// Screens arrive with the sky; wait for the move to finish before the shot.
    private func settleAndAttach(_ window: XCUIElement, name: String) {
        Thread.sleep(forTimeInterval: 2.5)
        attach(window, name: name)
    }
}
