import AppKit
import XCTest

/// Answers the real Sunrise screen with keys and clicks while other things on
/// the Mac compete for them. Only a live desktop session decides which window
/// gets an event, so unit tests cannot prove this. Runs on the isolated CI
/// Mac; it takes over the screen.
///
/// Every test closes Curfew when it ends, and the scenario also closes itself
/// after four minutes, so the screen cannot outlive a test that dies.
@MainActor
final class SunriseInputTests: XCTestCase {
    /// What competes with Sunrise for the keyboard.
    private enum Rival {
        case none
        /// A system alert that was already open, so Sunrise hides it.
        case alertBehind
        /// A system alert that opens while Sunrise is up.
        case alertDuring
        /// Another app that keeps coming to the front.
        case otherApp
        /// An alert of Curfew's own, open before Sunrise and hidden by it.
        case ownAlertBehind
        /// An alert of Curfew's own that opens while Sunrise is up.
        case ownAlertDuring
        /// Curfew's own main window, with the cursor in one of its fields.
        case mainWindow

        /// When Curfew opens its own alert, as `CURFEW_SUNRISE_ALERT` reads it.
        var ownAlert: String? {
            switch self {
            case .ownAlertBehind: "before"
            case .ownAlertDuring: "during"
            case .none, .alertBehind, .alertDuring, .otherApp, .mainWindow: nil
            }
        }
    }

    private static let question = "What is today for?"
    private static let answer = "ship it"

    private let app = XCUIApplication()
    private var started = Date()

    override func setUp() async throws {
        // A failed step says which input was lost; the later steps say whether
        // the person could still get out.
        continueAfterFailure = true
        started = Date()
    }

    // MARK: Answering

    func testAnswering() {
        answerSunrise(against: .none)
    }

    func testAnsweringOverAnAlertAlreadyOpen() {
        answerSunrise(against: .alertBehind)
    }

    func testAnsweringWhenAnAlertOpens() {
        answerSunrise(against: .alertDuring)
    }

    func testAnsweringAfterAnotherAppKeepsComingForward() {
        answerSunrise(against: .otherApp)
    }

    func testAnsweringOverCurfewsOwnFocusedField() {
        answerSunrise(against: .mainWindow)
    }

    func testAnsweringOverCurfewsOwnAlert() {
        answerSunrise(against: .ownAlertBehind)
    }

    func testAnsweringWhenCurfewsOwnAlertOpens() {
        answerSunrise(against: .ownAlertDuring)
    }

    // MARK: Steps

    private func answerSunrise(against rival: Rival) {
        guard openSunrise(against: rival) else { return }
        answerOpenSunrise()
    }

    /// Types without clicking the answer first, then clicks to the end.
    private func answerOpenSunrise() {
        let person = PersonInput(app: app)
        record("1 Sunrise is up, input \(person.route)")

        let field = app.textFields["sunrise-answer"]
        person.type(Self.answer)
        if !waitUntil(timeout: 5, { field.value as? String == Self.answer }) {
            XCTFail("Typing did not reach the answer: \(String(describing: field.value))")
            record("2 typing was lost")
            person.click(field)
            person.type(Self.answer)
        }
        XCTAssertTrue(
            waitUntil(timeout: 5) { (field.value as? String)?.contains(Self.answer) == true },
            "Clicking the answer and typing again did not reach it"
        )
        record("3 typed the answer")

        person.click(primaryButton)
        let rating = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "3 out of")).firstMatch
        if !rating.waitForExistence(timeout: 5) {
            XCTFail("Clicking Next did nothing; Next is \(primaryButton.debugDescription)")
            // Says whether Next is dead or only missed that one click.
            person.click(primaryButton)
            print("SUNRISE_INPUT second click worked: \(rating.waitForExistence(timeout: 5))")
        }
        record("4 clicked Next")
        guard rating.exists else { return }

        person.click(rating)
        XCTAssertTrue(
            waitUntil(timeout: 5) { rating.isSelected }, "Clicking a rating did nothing"
        )
        record("5 clicked a rating")

        person.click(primaryButton)
        XCTAssertTrue(
            waitUntil(timeout: 10) { !ScreenWindow.curfewCoversDisplay() },
            "Sunrise did not close after the last answer"
        )
        record("6 finished")
    }

    private func leaveSunrise(against rival: Rival) throws {
        let person = PersonInput(app: app)
        try XCTSkipUnless(
            person.postsEvents, "This Mac does not let the test runner hold a key down"
        )
        guard openSunrise(against: rival) else { return }
        record("1 Sunrise is up")
        person.holdEscape(for: 2.5)
        XCTAssertTrue(
            waitUntil(timeout: 5) { !ScreenWindow.curfewCoversDisplay() },
            "Holding Escape did not close Sunrise"
        )
        record("2 held Escape")
    }

    private var primaryButton: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "sunrise-start").firstMatch
    }

    // MARK: Setting the scene

    private func openSunrise(against rival: Rival) -> Bool {
        app.launchArguments = UITestLaunch.arguments
        app.launchEnvironment["CURFEW_DEMO_FIXTURE"] = "1"
        app.launchEnvironment["CURFEW_DEMO_SCENARIO"] = "background-sunrise"
        if rival == .mainWindow {
            app.launchEnvironment["CURFEW_SUNRISE_DELAY"] = "25"
        } else {
            app.launchArguments.append("--background")
        }
        app.launchEnvironment["CURFEW_SUNRISE_ALERT"] = rival.ownAlert
        if rival == .alertBehind {
            openAlert()
        }
        // Teardown blocks run last in, first out: Curfew closes first, so a
        // slow log read never leaves the screen covered.
        addTeardownBlock { @MainActor in self.attachInputLog() }
        addTeardownBlock { @MainActor in self.app.terminate() }
        app.launch()
        if rival == .mainWindow {
            focusMainWindowField()
        }
        guard waitUntil(timeout: 45, { ScreenWindow.curfewCoversDisplay() }),
              app.textFields["sunrise-answer"].waitForExistence(timeout: 10) else {
            XCTFail("Sunrise never opened: \(ScreenWindow.onScreen())")
            record("0 Sunrise never opened")
            return false
        }
        switch rival {
        case .alertDuring: openAlert()
        case .otherApp: keepBringingTextEditForward()
        case .none, .alertBehind, .ownAlertBehind, .ownAlertDuring, .mainWindow: break
        }
        // Sunrise checks its own focus once a second.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        return true
    }

    private func focusMainWindowField() {
        // The closed status menu keeps its own field with the same question,
        // so ask the main window. Today shows a button until it is pressed.
        let window = app.windows["main-workspace"]
        let question = NSPredicate(format: "label == %@", Self.question)
        let open = window.buttons.matching(question).firstMatch
        guard open.waitForExistence(timeout: 15) else {
            XCTFail("Today never showed its question")
            return
        }
        open.click()
        let field = window.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ AND (elementType == %lu OR elementType == %lu)", Self.question,
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue
        )).firstMatch
        guard field.waitForExistence(timeout: 5) else {
            XCTFail("Pressing Today's question did not open its field")
            return
        }
        app.typeKey("a", modifierFlags: [])
        XCTAssertEqual(field.value as? String, "a", "The main window's field was not focused")
        XCTAssertFalse(
            ScreenWindow.curfewCoversDisplay(), "Sunrise opened before the field had the cursor"
        )
    }

    /// The alert belongs to macOS, not to the test runner, as a permission or
    /// crash prompt does.
    private func openAlert() {
        var error: Int32 = 0
        let text = [
            kCFUserNotificationAlertHeaderKey as String: "A system alert",
            kCFUserNotificationAlertMessageKey as String: "It waits for an answer."
        ] as CFDictionary
        guard let alert = CFUserNotificationCreate(
            nil, 180, kCFUserNotificationNoteAlertLevel, &error, text
        ), error == 0 else {
            XCTFail("macOS did not open the alert: \(error)")
            return
        }
        addTeardownBlock { @MainActor in _ = CFUserNotificationCancel(alert) }
        XCTAssertTrue(
            waitUntil(timeout: 10) {
                ScreenWindow.onScreen().contains { $0.owner == "UserNotificationCenter" }
            },
            "The alert never reached the screen: \(ScreenWindow.onScreen())"
        )
    }

    private func keepBringingTextEditForward() {
        let editor = XCUIApplication(bundleIdentifier: "com.apple.TextEdit")
        addTeardownBlock { @MainActor in editor.terminate() }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        guard let url = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            XCTFail("TextEdit is not installed")
            return
        }
        for _ in 0 ..< 6 {
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
    }

    // MARK: Evidence

    /// Keeps what was on screen and who had the keyboard after each step.
    private func record(_ step: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = step
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "none"
        let windows = ScreenWindow.onScreen().prefix(12)
            .map { "\($0.owner) layer \($0.layer) \($0.bounds)" }.joined(separator: "\n")
        attach("front app: \(front)\n\(windows)", named: "\(step) (windows)")
        print("SUNRISE_INPUT \(name) \(step); front app: \(front)")
    }

    private func attachInputLog() {
        let seconds = Int(Date().timeIntervalSince(started)) + 5
        let log = Process()
        log.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        log.arguments = [
            "show", "--style", "compact", "--last", "\(seconds)s", "--predicate",
            #"subsystem == "studio.hypertext.curfew" AND category == "stage""#
        ]
        let output = Pipe()
        log.standardOutput = output
        log.standardError = output
        do {
            try log.run()
        } catch {
            attach("The log could not be read: \(error)", named: "Curfew's input log")
            return
        }
        let text = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
            ?? ""
        attach(text, named: "Curfew's input log")
        print("SUNRISE_INPUT_LOG \(name)\n\(text)")
    }

    private func attach(_ text: String, named name: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }
}

// MARK: Empty answers and other desktops

extension SunriseInputTests {
    func testClickingNextWithNoAnswerSaysWhy() {
        guard openSunrise(against: .none) else { return }
        PersonInput(app: app).click(primaryButton)
        let reminder = app.staticTexts["sunrise-reminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5), "Next gave no reply")
        record("0 clicked Next with no answer")
        answerOpenSunrise()
    }

    func testAnsweringAfterChangingDesktop() throws {
        let editor = FullScreenTextEdit.open()
        addTeardownBlock { @MainActor in editor.terminate() }
        XCUIApplication(bundleIdentifier: "com.apple.finder").activate()
        guard openSunrise(against: .none) else { return }

        var changes = 0
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { changes += 1 } }
        defer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        FullScreenTextEdit.activate()
        var changed = waitUntil(timeout: 5) { changes > 0 }
        if !changed {
            // The keys a person changes desktop with.
            app.typeKey(.rightArrow, modifierFlags: .control)
            changed = waitUntil(timeout: 5) { changes > 0 }
        }
        record("0 asked for the other desktop")
        try XCTSkipUnless(changed, "This Mac did not change desktop")
        // The slide takes about a second, and Sunrise checks its focus after it.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertTrue(ScreenWindow.curfewCoversDisplay(), "Sunrise does not cover this desktop")
        answerOpenSunrise()
    }
}

// MARK: Leaving

extension SunriseInputTests {
    func testHoldingEscapeLeavesOverAnAlertAlreadyOpen() throws {
        try leaveSunrise(against: .alertBehind)
    }

    func testHoldingEscapeLeavesWhenAnAlertOpens() throws {
        try leaveSunrise(against: .alertDuring)
    }

    func testHoldingEscapeLeavesAfterAnotherAppKeepsComingForward() throws {
        try leaveSunrise(against: .otherApp)
    }

    func testHoldingEscapeLeavesOverCurfewsOwnFocusedField() throws {
        try leaveSunrise(against: .mainWindow)
    }

    func testHoldingEscapeLeavesOverCurfewsOwnAlert() throws {
        try leaveSunrise(against: .ownAlertBehind)
    }

    func testHoldingTheButtonLeavesWithoutTheKeyboard() {
        guard openSunrise(against: .none) else { return }
        let leave = app.descendants(matching: .any).matching(identifier: "gate-leave").firstMatch
        PersonInput(app: app).hold(leave, for: 2.5)
        XCTAssertTrue(
            waitUntil(timeout: 5) { !ScreenWindow.curfewCoversDisplay() },
            "Holding the button did not close Sunrise"
        )
    }
}
