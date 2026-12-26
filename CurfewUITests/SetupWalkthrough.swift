import XCTest

/// Moves first-run setup along the way a person would, for the tests that
/// need a later screen. Setup opens on a scene that plays for a few seconds
/// before its choices arrive; "Skip" shows them at once.
///
/// A new screen's buttons rise in after the opening's camera move or the last
/// screen's exit. They are in the accessibility tree from the start but take
/// no clicks until they show, so every move here waits for its button to be
/// hittable and checks that the next screen came, pressing once more only if
/// the first press landed on a button that had not arrived yet.
@MainActor
enum SetupWalkthrough {
    /// Longest a button waits before it can be pressed.
    private static let arrival: TimeInterval = 3

    /// From the opening to its choices.
    static func skipOpening(in app: XCUIApplication, timeout: TimeInterval = 8) {
        let skip = app.buttons["Skip"]
        let local = app.buttons["This Mac only"]
        if skip.waitForExistence(timeout: timeout), !local.exists {
            press(skip, until: local, timeout: timeout)
        }
        XCTAssertTrue(local.waitForExistence(timeout: timeout))
    }

    /// From the opening to "When should this Mac be locked?".
    static func toQuestion(in app: XCUIApplication, timeout: TimeInterval = 8) {
        skipOpening(in: app, timeout: timeout)
        press(
            app.buttons["This Mac only"],
            until: app.staticTexts["When should this Mac be locked?"],
            timeout: timeout
        )
    }

    /// From the schedule, with "Use this schedule", through the questions to
    /// the permission screen.
    static func toPermission(in app: XCUIApplication, timeout: TimeInterval = 8) {
        press(
            app.buttons["Use this schedule"],
            until: app.staticTexts["What should Curfew ask you?"],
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
    /// risen in and nothing moved, it presses once more. When `question`, a
    /// button in an alert, comes up instead, it is pressed: setup asks first
    /// if its schedule would lock this Mac at the hour the test runs.
    static func press(
        _ button: XCUIElement,
        until next: XCUIElement,
        confirming question: XCUIElement? = nil,
        timeout: TimeInterval = 8,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(button.waitForExistence(timeout: timeout), file: file, line: line)
        waitUntilHittable(button)
        button.click()
        guard !next.waitForExistence(timeout: arrival) else { return }
        if let question, question.exists {
            question.click()
        } else if button.exists {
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
