import XCTest

/// Moves first-run setup along the way a person would, for the tests that
/// need a later screen. Setup opens on the account screen, then plays the
/// welcome's day, then says what Curfew does before asking anything.
///
/// A new screen's buttons wait for the sky before they rise in, up to about
/// two seconds after a long sweep such as curfew to sunrise. They are in the
/// accessibility tree from the start but take no clicks until they show, so
/// every move here waits for its button to be hittable and checks that the
/// next screen came, pressing once more only if the first press landed on a
/// button that had not arrived yet.
@MainActor
enum SetupWalkthrough {
    /// Longest a button waits for the sky before it can be pressed.
    private static let arrival: TimeInterval = 3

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
            press(begin, until: app.staticTexts["What Curfew does"], timeout: timeout)
        }
        XCTAssertTrue(app.staticTexts["What Curfew does"].waitForExistence(timeout: timeout))
        press(
            app.buttons["Continue"],
            until: app.staticTexts["When should your day end?"],
            timeout: timeout
        )
    }

    /// From the question, with "Use this schedule", through the questions at
    /// curfew and Sunrise to the permission screen.
    static func toPermission(in app: XCUIApplication, timeout: TimeInterval = 8) {
        press(
            app.buttons["Use this schedule"],
            until: app.staticTexts["At curfew, a few questions."],
            timeout: timeout
        )
        press(
            app.buttons["Continue"],
            until: app.staticTexts["When should your day start?"],
            timeout: timeout
        )
        press(
            app.buttons["Continue"],
            until: app.staticTexts["Let Curfew lock this Mac."],
            timeout: timeout
        )
    }

    /// Presses `button` once it can take a click and waits for `next`, the
    /// following screen's heading. If the press came before the button had
    /// risen in and nothing moved, it presses once more.
    static func press(
        _ button: XCUIElement,
        until next: XCUIElement,
        timeout: TimeInterval = 8,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(button.waitForExistence(timeout: timeout), file: file, line: line)
        waitUntilHittable(button)
        button.click()
        guard !next.waitForExistence(timeout: arrival) else { return }
        if button.exists {
            waitUntilHittable(button)
            button.click()
        }
        XCTAssertTrue(next.waitForExistence(timeout: timeout), file: file, line: line)
    }

    /// Waits up to ``arrival`` for `element` to take clicks. A button that
    /// never reports hittable is still pressed, and the caller checks the result.
    private static func waitUntilHittable(_ element: XCUIElement) {
        let deadline = Date().addingTimeInterval(arrival)
        while !element.isHittable, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }
}
