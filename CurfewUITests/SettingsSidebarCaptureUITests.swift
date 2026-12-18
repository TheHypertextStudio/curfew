import AppKit
import XCTest

@MainActor
extension CurfewUITests {
    /// Opens the real Settings window at its default size on Work blocks and,
    /// when CURFEW_CAPTURE_PATH is set, saves it for review against System
    /// Settings. Every page must stay reachable with its full title.
    func testSettingsSidebarShowsEveryPageWithItsFullTitle() throws {
        let app = launchFixture("settings")
        defer { app.terminate() }

        let category = app.descendants(matching: .any)["settings-category-workBlocks"]
        XCTAssertTrue(category.waitForExistence(timeout: 5))
        category.click()
        XCTAssertTrue(app.staticTexts["Now"].waitForExistence(timeout: 3))
        let window = app.windows.firstMatch
        if let path = ProcessInfo.processInfo.environment["CURFEW_CAPTURE_PATH"] {
            try window.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
        }
        // A sidebar narrower than this truncates "Warnings and limits".
        XCTAssertGreaterThanOrEqual(app.outlines.firstMatch.frame.width, 220)
        for title in ["Warnings and limits", "Protected work", "Work blocks", "Integrations"] {
            XCTAssertTrue(app.staticTexts[title].exists, "\(title) is missing from the sidebar")
        }
    }
}
