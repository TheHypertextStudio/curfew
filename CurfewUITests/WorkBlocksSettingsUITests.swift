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
            app.staticTexts["Draft the spring fundraiser posts"].waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.staticTexts["Docket task · until you finish the task"].exists)
        XCTAssertTrue(app.buttons["Add profile"].exists)
    }
}

@MainActor
extension CurfewUITests {
    /// The settings fixture runs a Docket block, so the website-limits switch
    /// must stay on and refuse a click until the block ends.
    func testWebsiteLimitsSwitchIsLockedDuringAWorkBlock() {
        let app = launchFixture("settings")
        defer { app.terminate() }

        let category = app.descendants(matching: .any)["settings-category-workBlocks"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.click()
        let toggle = app.descendants(matching: .any)["task-browser-enforcement-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let capture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        capture.name = "website-limits-locked-during-block"
        capture.lifetime = .keepAlways
        add(capture)

        XCTAssertFalse(toggle.isEnabled)
        // The fixture's Docket block lasts until its task is done.
        XCTAssertTrue(app.staticTexts["Locked until the task is done"].exists)
    }
}
