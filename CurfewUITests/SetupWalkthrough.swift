import XCTest

/// Moves first-run setup along the way a person would, for the tests that
/// need a later screen. Setup opens on the account screen, then plays the
/// welcome's day, then says what Curfew does before asking anything.
@MainActor
enum SetupWalkthrough {
    /// From the account screen to "When should your day end?".
    static func toQuestion(in app: XCUIApplication, timeout: TimeInterval = 8) {
        let local = app.buttons["Use on this Mac only"]
        XCTAssertTrue(local.waitForExistence(timeout: timeout))
        local.click()
        let skip = app.buttons["Skip intro"]
        if skip.waitForExistence(timeout: timeout) {
            skip.click()
        } else {
            let begin = app.buttons["Get started"]
            XCTAssertTrue(begin.waitForExistence(timeout: timeout))
            begin.click()
        }
        XCTAssertTrue(app.staticTexts["What Curfew does"].waitForExistence(timeout: timeout))
        app.buttons["Continue"].click()
        XCTAssertTrue(
            app.staticTexts["When should your day end?"].waitForExistence(timeout: timeout)
        )
    }

    /// From the question, with "Use this schedule", through the questions at
    /// curfew and Sunrise to the permission screen.
    static func toPermission(in app: XCUIApplication, timeout: TimeInterval = 8) {
        app.buttons["Use this schedule"].click()
        XCTAssertTrue(
            app.staticTexts["At curfew, a few questions."].waitForExistence(timeout: timeout)
        )
        app.buttons["Continue"].click()
        XCTAssertTrue(
            app.staticTexts["When should your day start?"].waitForExistence(timeout: timeout)
        )
        app.buttons["Continue"].click()
        XCTAssertTrue(
            app.staticTexts["Let Curfew hold the lock."].waitForExistence(timeout: timeout)
        )
    }
}
