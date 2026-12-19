import XCTest

@MainActor
extension CurfewUITests {
    /// Every Settings row with a trailing chevron opens its own page and
    /// returns with Done. The run keeps a picture of each page.
    func testSettingsDetailRowsOpenTheirPages() {
        let app = launchFixture("settings")
        defer { app.terminate() }

        for visit in DetailVisit.all {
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

private struct DetailVisit {
    let category: String
    let row: String?
    let name: String

    static let all: [DetailVisit] = [
        DetailVisit(category: "workBlocks", row: nil, name: "work-blocks"),
        DetailVisit(
            category: "workBlocks",
            row: "work-block-source-docket",
            name: "work-blocks-docket"
        ),
        DetailVisit(
            category: "workBlocks",
            row: "work-block-source-calendar",
            name: "work-blocks-calendar"
        ),
        DetailVisit(
            category: "workBlocks",
            row: "work-block-source-scripts",
            name: "work-blocks-scripts"
        ),
        DetailVisit(category: "integrations", row: nil, name: "integrations"),
        DetailVisit(category: "enforcement", row: "warning-times", name: "warning-times"),
        DetailVisit(
            category: "protectedWork",
            row: "protected-work-commands",
            name: "protected-work-commands"
        ),
        DetailVisit(category: "presence", row: "presence-privacy", name: "presence-privacy")
    ]
}
