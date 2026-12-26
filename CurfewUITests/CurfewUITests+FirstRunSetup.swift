import XCTest

/// First-run setup in the real app, in the order a person meets it. The demo
/// fixture trusts Accessibility and never arms enforcement, so the walk passes
/// the point where setup turns on without locking this Mac.
@MainActor
extension CurfewUITests {
    func testSetupRunsFromTheOpeningToTheLastScreen() {
        let app = launchFixture("getting-started")
        let window = setupWindow(in: app)
        // The opening plays by itself and brings the choices.
        for moment in 1 ... 5 {
            keepPicture(of: window, name: "setup-00-opening-\(moment)")
            Thread.sleep(forTimeInterval: 1.5)
        }
        let local = app.buttons["This Mac only"]
        XCTAssertTrue(local.waitForExistence(timeout: 10))
        settle(window, name: "setup-01-account")

        SetupWalkthrough.press(
            local, until: app.staticTexts["When should this Mac be locked?"]
        )
        settle(window, name: "setup-02-schedule")
        app.descendants(matching: .any)["Later on weekends"].firstMatch.click()
        settle(window, name: "setup-03-schedule-weekends")

        let screens = [
            ("Use this schedule", "What should Curfew ask you?", "setup-04-questions"),
            ("Continue", "Let Curfew lock this Mac.", "setup-05-permission"),
            ("Continue", "When should warnings start?", "setup-06-warnings"),
            ("Continue", "Stay locked after a restart.", "setup-07-restart"),
            ("Continue", "Start work blocks from your tools.", "setup-08-tools")
        ]
        for (button, heading, name) in screens {
            SetupWalkthrough.press(
                app.buttons[button], until: app.staticTexts[heading],
                confirming: app.buttons["Finish and lock"]
            )
            settle(window, name: name)
        }
        app.buttons["Continue"].click()
        XCTAssertTrue(app.buttons["Open Curfew"].waitForExistence(timeout: 8))
        settle(window, name: "setup-09-ready")
    }

    func testSetupNightMovesByDragAndByArrowKey() {
        let app = launchFixture("getting-started")
        let window = setupWindow(in: app)
        SetupWalkthrough.toQuestion(in: app)
        Thread.sleep(forTimeInterval: 2)
        let end = app.descendants(matching: .any)["Wednesday, locks"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5), app.debugDescription)
        let before = time(of: end)
        XCTAssertFalse(before.isEmpty, "VoiceOver has no time to read.\n\(app.debugDescription)")

        let grip = end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.click(forDuration: 0.3, thenDragTo: grip.withOffset(CGVector(dx: 60, dy: 0)))
        let dragged = time(of: end)
        XCTAssertNotEqual(dragged, before, "Dragging a night's end moves its time.")

        end.click()
        app.typeKey(.leftArrow, modifierFlags: [])
        let stepped = time(of: end)
        XCTAssertNotEqual(stepped, dragged, "An arrow key moves the night's end.")
        keepPicture(of: window, name: "setup-night-moved")
    }

    /// A slider's value can arrive as its words or as a number.
    private func time(of end: XCUIElement) -> String {
        end.value.map { String(describing: $0) } ?? ""
    }

    private func setupWindow(in app: XCUIApplication) -> XCUIElement {
        let window = app.windows.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "getting-started"
        )).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        return window
    }

    /// Screens arrive with the sky; wait for the move to finish before the picture.
    private func settle(_ window: XCUIElement, name: String) {
        Thread.sleep(forTimeInterval: 2)
        keepPicture(of: window, name: name)
    }

    private func keepPicture(of window: XCUIElement, name: String) {
        let picture = XCTAttachment(screenshot: window.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
