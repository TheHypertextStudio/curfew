import XCTest

@MainActor
extension CurfewUITests {
    /// Every Settings row with a trailing chevron opens its own page and
    /// returns with Done. The run keeps a picture of each page.
    func testSettingsDetailRowsOpenTheirPages() {
        let app = launchFixture("settings")
        defer { app.terminate() }

        let visits: [(category: String, row: String?, name: String)] = [
            ("workBlocks", nil, "work-blocks"),
            ("workBlocks", "work-block-source-docket", "work-blocks-docket"),
            ("workBlocks", "work-block-source-calendar", "work-blocks-calendar"),
            ("workBlocks", "work-block-source-scripts", "work-blocks-scripts"),
            ("integrations", nil, "integrations"),
            ("enforcement", "warning-times", "warning-times"),
            ("protectedWork", "protected-work-commands", "protected-work-commands"),
            ("presence", "presence-privacy", "presence-privacy")
        ]
        for visit in visits {
            let category = app.descendants(matching: .any)["settings-category-\(visit.category)"]
            XCTAssertTrue(category.waitForExistence(timeout: 5), visit.category)
            category.click()
            if let row = visit.row {
                let button = app.buttons[row]
                XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
                button.click()
                XCTAssertTrue(
                    app.buttons["settings-detail-done"].waitForExistence(timeout: 3), row
                )
            }
            keep(app, named: visit.name)
            if visit.row != nil {
                app.buttons["settings-detail-done"].click()
            }
        }

        app.descendants(matching: .any)["settings-category-workBlocks"].click()
        let toggle = app.descendants(matching: .any)["task-browser-enforcement-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        app.buttons["work-block-source-scripts"].coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        ).scroll(byDeltaX: 0, deltaY: 800)
        keep(app, named: "work-blocks-while-running")
    }

    private func keep(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
