import XCTest

@MainActor
extension CurfewUITests {
    /// The settings fixture seeds a running Docket task, so Work blocks shows
    /// that block and names Docket as what started it.
    func testWorkBlocksSettingsShowsTheRunningBlockAndItsSource() {
        let app = launchFixture("settings")
        defer { app.terminate() }

        let category = app.descendants(matching: .any)["settings-category-workBlocks"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.click()
        _ = app.staticTexts["Now"].waitForExistence(timeout: 3)
        let capture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        capture.name = "work-blocks-settings"
        capture.lifetime = .keepAlways
        add(capture)

        XCTAssertTrue(
            app.staticTexts["Complete LVBT social strategy"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.staticTexts["Docket task · until you finish the task"].exists)
        XCTAssertTrue(app.buttons["Add profile"].exists)
    }
}
