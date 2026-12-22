import XCTest

/// Opens every demo state in the real app and checks what it says, what it
/// offers and that it fits. It keeps no images: release stills and stories come
/// from `collateral/matrix.json`.
final class StateReviewTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCriticalStateMatrix() {
        for appearance in ["light", "dark"] {
            for size in ["default", "minimum"] {
                for state in [
                    "accessibility-denied",
                    "helper-unauthorized",
                    "assistant-on",
                    "license-invalid"
                ] {
                    let app = launch("settings", state: state, appearance: appearance, size: size)
                    let window = app.windows["com_apple_SwiftUI_Settings_window"]
                    XCTAssertTrue(window.waitForExistence(timeout: 8))
                    assertSettingsState(state, in: app)
                    if state == "assistant-on" {
                        app.buttons["manual-assistant-setup"].click()
                        XCTAssertTrue(
                            app.buttons["copy-assistant-config"]
                                .waitForExistence(timeout: 3)
                        )
                    }
                    assertUnclipped(window, name: "critical-\(state)-\(appearance)-\(size)")
                    app.terminate()
                }
                let app = launch("settings", appearance: appearance, size: size)
                app.descendants(matching: .any)["settings-category-advanced"].click()
                app.buttons["Uninstall Curfew…"].click()
                let alert = app.dialogs.firstMatch
                XCTAssertTrue(alert.waitForExistence(timeout: 5))
                assertText("This cannot be undone.", in: app)
                XCTAssertTrue(alert.buttons["Uninstall"].exists)
                XCTAssertTrue(alert.buttons["Cancel"].exists)
                XCTAssertGreaterThan(alert.frame.width, 220)
                alert.buttons["Cancel"].click()
                app.terminate()
            }
        }
    }

    @MainActor
    func testWorkspaceMatrix() {
        for appearance in ["light", "dark"] {
            for size in ["default", "minimum"] {
                for scenario in ["overview", "configuration", "this-week", "getting-started"] {
                    let app = launch(scenario, appearance: appearance, size: size)
                    let prefix = scenario == "getting-started"
                        ? "getting-started" : "main-workspace"
                    let window = app.windows.matching(NSPredicate(
                        format: "identifier BEGINSWITH %@",
                        prefix
                    )).firstMatch
                    XCTAssertTrue(window.waitForExistence(timeout: 8))
                    assertUnclipped(window, name: "\(scenario)-\(appearance)-\(size)")
                    if ["configuration", "this-week"].contains(scenario) {
                        scrollToBottom(window)
                        assertUnclipped(window, name: "\(scenario)-bottom-\(appearance)-\(size)")
                    }
                    if scenario == "getting-started" {
                        SetupWalkthrough.toQuestion(in: app)
                        XCTAssertTrue(app.buttons["No schedule yet"].isHittable)
                        assertUnclipped(window, name: "setup-question-\(appearance)-\(size)")
                        SetupWalkthrough.toPermission(in: app)
                        assertUnclipped(window, name: "setup-permission-\(appearance)-\(size)")
                    }
                    if scenario == "this-week" {
                        app.buttons["journal-edit-prompts"].firstMatch.click()
                        XCTAssertTrue(
                            app.descendants(matching: .any)["Ask at Sunrise"].firstMatch
                                .waitForExistence(timeout: 3)
                        )
                        assertUnclipped(window, name: "prompts-\(appearance)-\(size)")
                        scrollToBottom(window)
                        assertUnclipped(window, name: "prompts-bottom-\(appearance)-\(size)")
                    }
                    app.terminate()
                }
            }
        }
    }

    @MainActor
    func testDistinctSettingsStates() {
        let states = [
            "ready",
            "accessibility-denied",
            "tap-down",
            "helper-approval",
            "helper-unauthorized",
            "helper-stale",
            "helper-registration",
            "login-approval",
            "limits-none",
            "assistant-on",
            "assistant-read-only",
            "assistant-automatic",
            "assistant-pending",
            "claude-absent",
            "claude-configured",
            "license-invalid",
            "license-lifetime",
            "license-subscription",
            "license-expired",
            "cloud-idle",
            "cloud-syncing",
            "cloud-synced",
            "cloud-failed",
            "cloud-unavailable",
            "calendar-denied",
            "calendar-empty"
        ]
        for state in states {
            let app = launch("settings", state: state)
            let window = app.windows["com_apple_SwiftUI_Settings_window"]
            XCTAssertTrue(window.waitForExistence(timeout: 8))
            assertSettingsState(state, in: app)
            assertUnclipped(window, name: "state-\(state)")
            if state.hasPrefix("assistant-") || state.hasPrefix("claude-")
                || state.hasPrefix("cloud-") || state.hasPrefix("calendar-") {
                scrollToBottom(window)
                assertUnclipped(window, name: "state-\(state)-details")
            }
            if state == "assistant-pending" {
                app.buttons["review-ai-request"].click()
                XCTAssertTrue(app.buttons["Approve"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["Deny"].exists)
                let sheet = app.sheets.firstMatch
                XCTAssertTrue(sheet.waitForExistence(timeout: 3))
                assertUnclipped(sheet, name: "pending-ai-request")
            }
            app.terminate()
        }
    }

    @MainActor
    func testDistinctWorkspaceStates() {
        for (scenario, states) in [
            ("configuration", ["schedule-pending", "schedule-applied", "schedule-overnight"]),
            // A day off reads "No curfew today." only while Curfew enforces,
            // which the demo never does; TodayBehaviorTests covers it instead.
            ("overview", ["accessibility-denied"]),
            ("this-week", ["journal-populated", "prompts-empty"]),
            (
                "lockout",
                [
                    "override-cooldown",
                    "override-invalid",
                    "override-ready",
                    "overrides-exhausted",
                    "shutdown-denied",
                    "shutdown-failed"
                ]
            )
        ] {
            for state in states {
                let app = launch(scenario, state: state)
                if scenario == "lockout" {
                    let overlay = app.descendants(matching: .any)["lockout-screen"]
                    XCTAssertTrue(overlay.waitForExistence(timeout: 8))
                    assertWorkspaceState(state, in: app)
                    assertUnclipped(overlay, name: "state-\(state)")
                } else {
                    let window = app.windows.matching(NSPredicate(
                        format: "identifier BEGINSWITH %@",
                        "main-workspace"
                    )).firstMatch
                    XCTAssertTrue(window.waitForExistence(timeout: 8))
                    if state == "prompts-empty" {
                        app.buttons["journal-edit-prompts"].firstMatch.click()
                    }
                    assertWorkspaceState(state, in: app)
                    assertUnclipped(window, name: "state-\(state)")
                    if state == "journal-populated" {
                        scrollToBottom(window)
                        assertUnclipped(window, name: "state-journal-populated-bottom")
                    }
                }
                app.terminate()
            }
        }
    }

    @MainActor
    func testOverlays() {
        for appearance in ["light", "dark"] {
            var app = launch("early-warning", appearance: appearance)
            let notice = app.descendants(matching: .any)["early-warning-notice"]
            XCTAssertTrue(notice.waitForExistence(timeout: 8))
            assertUnclipped(notice, name: "early-warning-\(appearance)")
            app.terminate()
            app = launch("warning", appearance: appearance)
            XCTAssertTrue(app.staticTexts["warning-countdown"].waitForExistence(timeout: 8))
            // The notice shows "2:00" and speaks "2 minutes to curfew".
            let countdown = app.staticTexts["warning-countdown"]
            XCTAssertTrue(
                [countdown.label, countdown.value as? String].contains("2 minutes to curfew"),
                countdown.debugDescription
            )
            let warning = app.descendants(matching: .any)["early-warning-notice"]
            XCTAssertTrue(warning.waitForExistence(timeout: 3))
            XCTAssertGreaterThan(warning.frame.width, 80)
            XCTAssertLessThan(warning.frame.height, 140)
            app.terminate()
            app = launch("lockout", appearance: appearance)
            let overlay = app.descendants(matching: .any)["lockout-screen"]
            XCTAssertTrue(overlay.waitForExistence(timeout: 8))
            assertUnclipped(overlay, name: "lockout-transition-\(appearance)")
            Thread.sleep(forTimeInterval: 3.2)
            assertUnclipped(overlay, name: "lockout-\(appearance)")
            app.terminate()
        }
    }
}

@MainActor
extension StateReviewTests {
    func testOverrideContrast() {
        for appearance in ["light", "dark"] {
            for state in ["override-invalid", "override-ready"] {
                let app = launch("lockout", state: state, appearance: appearance)
                let overlay = app.descendants(matching: .any)["lockout-screen"]
                XCTAssertTrue(overlay.waitForExistence(timeout: 8))
                assertWorkspaceState(state, in: app)
                assertUnclipped(overlay, name: "override-\(state)-\(appearance)")
                app.terminate()
            }
        }
    }

    func launch(
        _ scenario: String,
        state: String = "default",
        appearance: String = "light",
        size: String = "default"
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = [
            "CURFEW_DEMO_FIXTURE": "1",
            "CURFEW_DEMO_SCENARIO": scenario,
            "CURFEW_DEMO_STATE": state,
            "CURFEW_DEMO_APPEARANCE": appearance,
            "CURFEW_DEMO_SIZE": size
        ]
        app.launchArguments = UITestLaunch.arguments
        app.launch()
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
        if scenario == "settings" {
            app.typeKey(",", modifierFlags: .command)
        }
        return app
    }

    func scrollToBottom(_ window: XCUIElement) {
        let detail = window.scrollViews["settings-detail"]
        guard let pane = detail.exists ? detail : window.scrollViews.allElementsBoundByIndex
            .max(by: {
                $0.frame.width < $1.frame.width
            }) else {
            XCTFail("Checking the lower part requires a content pane")
            return
        }
        XCTAssertTrue(pane.exists, "Checking the lower part requires a scrollable content pane")
        pane.scroll(byDeltaX: 0, deltaY: 10000)
        func bottomOfContent() -> CGFloat {
            let content = pane.staticTexts.allElementsBoundByIndex
                + pane.buttons.allElementsBoundByIndex
                + pane.textFields.allElementsBoundByIndex
                + pane.popUpButtons.allElementsBoundByIndex
            return content.map(\.frame.maxY).max() ?? pane.frame.maxY
        }
        if bottomOfContent() > pane.frame.maxY + 2 {
            // Wheel direction differs between native panes. Verify the result
            // rather than assuming the first scroll reached the lower controls.
            pane.scroll(byDeltaX: 0, deltaY: -10000)
        }
        let contentFits = bottomOfContent() <= pane.frame.maxY + 2
        let bars = pane.scrollBars.allElementsBoundByIndex.filter {
            $0.frame.height > $0.frame.width
        }
        if let bar = bars.first {
            let value = Double(String(describing: bar.value ?? ""))
            XCTAssertNotNil(value, "The vertical scroll position must be readable")
            XCTAssertTrue(
                (value ?? 0) >= 0.99 || contentFits,
                "The pane must reach the bottom or show all lower content"
            )
        } else {
            XCTAssertTrue(contentFits, "Without a scroll bar, all lower content must fit")
        }
    }

    /// Fails when the surface runs off the display, which a screenshot shows as
    /// a different scale on each axis. `name` says which state failed.
    func assertUnclipped(_ element: XCUIElement, name: String) {
        XCTAssertTrue(element.exists, name)
        XCTAssertGreaterThan(element.frame.width, 300, name)
        XCTAssertGreaterThanOrEqual(element.frame.height, 100, name)
        let screenshot = element.screenshot()
        let horizontalScale = screenshot.image.size.width / element.frame.width
        let verticalScale = screenshot.image.size.height / element.frame.height
        XCTAssertGreaterThanOrEqual(horizontalScale, 1, name)
        XCTAssertEqual(
            horizontalScale, verticalScale, accuracy: 0.03,
            "\(name) must keep the same scale on both axes"
        )
    }
}

@MainActor
extension StateReviewTests {
    func testSettingsMatrix() {
        for appearance in ["light", "dark"] {
            for size in ["default", "minimum"] {
                let app = launch("settings", state: "ready", appearance: appearance, size: size)
                let window = app.windows["com_apple_SwiftUI_Settings_window"]
                XCTAssertTrue(window.waitForExistence(timeout: 8))
                for section in [
                    "general",
                    "enforcement",
                    "presence",
                    "shutdown",
                    "protectedWork",
                    "account",
                    "integrations",
                    "advanced",
                    "about"
                ] {
                    app.descendants(matching: .any)["settings-category-\(section)"].click()
                    XCTAssertTrue(
                        app.scrollViews["settings-page-\(section)"]
                            .waitForExistence(timeout: 3)
                    )
                    let titles = [
                        "general": "Shortcut blocking",
                        "enforcement": "More time and overrides",
                        "presence": "Presence",
                        "shutdown": "Shut down after curfew",
                        "protectedWork": "Protected work",
                        "account": "Curfew Account",
                        "integrations": "AI assistants",
                        "advanced": "Remove Curfew",
                        "about": "Curfew Plus"
                    ]
                    assertText(titles[section] ?? section, in: app)
                    if section == "integrations" {
                        XCTAssertTrue(app.buttons["install-command-line-tool"].exists)
                        assertText("Command line", in: app)
                    }
                    if section == "account" {
                        assertText("Curfew Account", in: app)
                        XCTAssertTrue(window.staticTexts["Curfew Account"].exists)
                    }
                    assertUnclipped(window, name: "settings-\(section)-\(appearance)-\(size)")
                    scrollToBottom(window)
                    assertUnclipped(
                        window,
                        name: "settings-\(section)-bottom-\(appearance)-\(size)"
                    )
                }
                app.terminate()
            }
        }
    }
}
