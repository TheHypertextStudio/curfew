import XCTest

/// Opens the real status-item menu; never substitutes a workspace or desktop image.
@MainActor
private enum MenuBarCapture {
    /// Clicks the status item and returns the status card at the top of the
    /// menu, after checking the native items under it.
    static func open(_ app: XCUIApplication) -> XCUIElement {
        let identified = app.descendants(matching: .any)
            .matching(identifier: "curfew-status-item").firstMatch
        let labeled = app.menuBars.menuBarItems.matching(NSPredicate(
            format: "label ENDSWITH %@", " status"
        )).firstMatch
        let item = identified.waitForExistence(timeout: 5) ? identified : labeled
        XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
        item.click()
        let card = app.descendants(matching: .any)
            .matching(identifier: "curfew-menu-status").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), app.debugDescription)
        // MenuStatusCard.menuWidth: the sky spans the whole menu.
        XCTAssertEqual(card.frame.width, 336, accuracy: 2)
        // The card's height follows its text (131 pt for a one-line statement),
        // so only rule out a menu-bar-height placeholder standing in for it.
        XCTAssertGreaterThan(card.frame.height, 100)
        XCTAssertTrue(app.menuItems["Open Curfew"].exists)
        XCTAssertTrue(app.menuItems["Settings\u{2026}"].exists)
        return card
    }

    /// The whole open menu, card and native items, for captures.
    static func menu(around card: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        let menu = app.menus.containing(.any, identifier: "curfew-menu-status").firstMatch
        return menu.exists ? menu : card
    }

    /// With Curfew off, the popover says so, offers to turn it back on, and
    /// offers no more time: there is no curfew to extend.
    static func assertOffWithoutMoreTime(
        _ popover: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let off = "Curfew is off."
        XCTAssertTrue(popover.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ OR value BEGINSWITH %@", off, off
        )).firstMatch.exists, file: file, line: line)
        XCTAssertTrue(popover.buttons["Turn on Curfew"].exists, file: file, line: line)
        XCTAssertFalse(popover.buttons.matching(NSPredicate(
            format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "more minute", "extension"
        )).firstMatch.exists, file: file, line: line)
    }
}

@MainActor
extension CurfewUITests {
    func testMenuBarPopoverOpensActualView() {
        let app = launchFixture("menu-bar", state: "ready")
        let popover = MenuBarCapture.open(app)
        XCTAssertFalse(popover.buttons["Finish Setup"].exists)
    }

    func testOffMenuDoesNotOfferAnExtensionDuringScheduledWarning() {
        let app = launchFixture("menu-bar", state: "menu-off-warning")
        let popover = MenuBarCapture.open(app)
        MenuBarCapture.assertOffWithoutMoreTime(popover)
        XCTAssertFalse(popover.buttons["Call it a day"].exists)
    }
}

@MainActor
extension MarketingCaptureTests {
    func testCaptureMenuBar() {
        for appearance in ["light", "dark"] {
            for state in [
                "ready", "accessibility-denied", "tap-down", "helper-unauthorized",
                "menu-off-warning"
            ] {
                let app = launch("menu-bar", state: state, appearance: appearance)
                let popover = MenuBarCapture.open(app)
                switch state {
                case "menu-off-warning":
                    MenuBarCapture.assertOffWithoutMoreTime(popover)
                case "accessibility-denied":
                    XCTAssertTrue(popover.staticTexts[
                        "Accessibility access needed to block shortcuts during lockout."
                    ].exists)
                    XCTAssertTrue(popover.buttons["Restore blocking"].exists)
                case "tap-down":
                    XCTAssertTrue(popover.staticTexts[
                        "Keyboard shortcut blocking was interrupted. "
                            + "Choose Restore shortcut blocking to retry."
                    ].exists)
                    XCTAssertTrue(popover.buttons["Restore blocking"].exists)
                case "helper-unauthorized":
                    XCTAssertTrue(popover.staticTexts[
                        "The Curfew helper can't verify Curfew. "
                            + "Reinstall it from the official website."
                    ].exists)
                    XCTAssertFalse(popover.buttons["Restore blocking"].exists)
                    XCTAssertTrue(popover.buttons["Open settings"].exists)
                default:
                    XCTAssertFalse(popover.buttons["Restore blocking"].exists)
                }
                attach(
                    MenuBarCapture.menu(around: popover, in: app),
                    name: "menu-bar-\(state)-\(appearance)"
                )
                app.terminate()
            }
        }
    }
}
