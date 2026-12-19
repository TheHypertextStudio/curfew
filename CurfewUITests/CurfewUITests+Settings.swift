import XCTest

@MainActor
extension CurfewUITests {
    func testGeneralPermissionFailureFitsMinimumWindow() {
        let app = XCUIApplication()
        app.launchEnvironment = [
            "CURFEW_DEMO_FIXTURE": "1", "CURFEW_DEMO_SCENARIO": "settings",
            "CURFEW_DEMO_STATE": "accessibility-denied", "CURFEW_DEMO_SIZE": "minimum"
        ]
        app.launchArguments = UITestLaunch.arguments
        app.launch()
        app.activate()
        app.typeKey(",", modifierFlags: .command)
        let window = app.windows["com_apple_SwiftUI_Settings_window"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Restore shortcut blocking"].exists)
        XCTAssertLessThan(app.buttons["Review setup…"].frame.maxY, window.frame.maxY - 12)
    }

    func testAssistantReadAccessIsExplainedBeforeEnabling() {
        let app = launchFixture("settings", state: "ready")
        app.descendants(matching: .any)["settings-category-integrations"].click()
        let explanation = "While enabled, local assistants can read your Curfew status, "
            + "schedule, activity, and reflection text. They can't end the lock or turn off Curfew."
        let readAccess = app.staticTexts.matching(NSPredicate(
            format: "label == %@ OR value == %@", explanation, explanation
        )).firstMatch
        XCTAssertTrue(readAccess.waitForExistence(timeout: 3))
        XCTAssertFalse(app.popUpButtons["assistant-policy"].exists)
    }

    func testGeneralHelperFailureFitsMinimumWindow() {
        let app = XCUIApplication()
        app.launchEnvironment = [
            "CURFEW_DEMO_FIXTURE": "1", "CURFEW_DEMO_SCENARIO": "settings",
            "CURFEW_DEMO_SIZE": "minimum"
        ]
        app.launchArguments = UITestLaunch.arguments
        app.launch()
        app.activate()
        app.typeKey(",", modifierFlags: .command)
        let window = app.windows["com_apple_SwiftUI_Settings_window"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        app.descendants(matching: .any)["settings-category-general"].click()
        let review = app.buttons["Review setup…"]
        XCTAssertTrue(review.exists)
        XCTAssertLessThan(review.frame.maxY, window.frame.maxY - 12)
        XCTAssertFalse(app.staticTexts["The Curfew helper needs attention"].exists)
        assertHelperFailureIsStated(in: app)
    }

    func testSettingsSidebarSupportsArrowKeys() {
        let app = launchFixture("settings", state: "ready")
        app.descendants(matching: .any)["settings-category-general"].click()
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["More time and overrides"].waitForExistence(timeout: 3))
        app.typeKey(.upArrow, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["Shortcut blocking"].waitForExistence(timeout: 3))
    }

    func testManageAIAccessAlwaysOpensConnections() {
        let app = launchFixture("this-week")
        app.buttons["journal-edit-prompts"].firstMatch.click()
        let manage = app.buttons["Manage AI access…"]
        XCTAssertTrue(manage.waitForExistence(timeout: 3))
        // Scroll the prompt editor itself: the Journal behind the sheet is the
        // wider scroll view, and scrolling it leaves the button out of reach.
        // On macOS a negative delta moves the content up, toward its last row.
        let editor = app.scrollViews["reflection-prompts"]
        for _ in 0 ..< 5 where !manage.isHittable {
            editor.scroll(byDeltaX: 0, deltaY: -1000)
        }
        XCTAssertTrue(manage.isHittable)
        manage.click()
        XCTAssertTrue(app.scrollViews["settings-page-integrations"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["settings-category-general"].click()
        XCTAssertTrue(app.scrollViews["settings-page-general"].waitForExistence(timeout: 3))
        app.windows["main-workspace"].click()
        manage.click()
        XCTAssertTrue(app.scrollViews["settings-page-integrations"].waitForExistence(timeout: 3))
    }
}
