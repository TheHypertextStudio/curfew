import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Answers the Sunrise gate through the covering window the stage made:
/// typing goes through the field editor, Return arrives as a key event sent
/// to the window, and buttons are pressed through the accessibility tree.
/// Each test puts the window through something a night does to it first (the
/// lock, another Space, lost focus) and then requires that the person can
/// still finish.
///
/// Mouse clicks are not covered. SwiftUI ignores mouse events in a window
/// that is not on screen, even for a lone button, and a unit test must never
/// put a covering window on anyone's screen.
@Suite(.oneGateAtATime)
@MainActor
struct SunriseGateInteractionTests {
    enum Submit: String, CaseIterable, Sendable {
        /// The button's own action, as VoiceOver presses it.
        case press
        case returnKey
    }

    /// How the gate opens over the night's window.
    enum Opening: String, CaseIterable, Sendable {
        /// The gate's flag is set over the draft the model already holds.
        case flag
        /// The phase change opens it, which makes new pages and a new draft.
        case phaseChange
    }

    // MARK: - Scenarios

    @Test("A gate that opens at launch can be finished", arguments: Submit.allCases)
    func freshGate(submit: Submit) async throws {
        let gate = try GateHarness()
        await gate.settle()
        try await gate.type("ship it", in: gate.window)
        try await gate.finish(in: gate.window, submit: submit)
    }

    @Test(
        "A gate that follows the night in the same window can be finished",
        arguments: Submit.allCases, Opening.allCases
    )
    func afterNight(submit: Submit, opening: Opening) async throws {
        let gate = try await GateHarness.afterNight(opening)
        try await gate.type("ship it", in: gate.window)
        try await gate.finish(in: gate.window, submit: submit)
    }

    @Test(
        "A gate can be finished in the window of a second Space",
        arguments: Submit.allCases, Opening.allCases
    )
    func secondSpace(submit: Submit, opening: Opening) async throws {
        let gate = try await GateHarness.afterNight(opening)
        let first = try gate.window
        let second = try await gate.openSpace(leaving: [first])
        try await gate.type("ship it", in: second)
        try await gate.finish(in: second, submit: submit)
    }

    @Test(
        "A half-typed answer survives a visit to another Space",
        arguments: Submit.allCases, Opening.allCases
    )
    func thereAndBack(submit: Submit, opening: Opening) async throws {
        let gate = try await GateHarness.afterNight(opening)
        let first = try gate.window
        try await gate.type("ship", in: first)
        let second = try await gate.openSpace(leaving: [first])
        try gate.expectAnswer("ship", in: [first, second], "second Space opened")
        try await gate.goTo(first, leaving: [second])
        try gate.expectAnswer("ship", in: [first, second], "back on the first Space")
        try await gate.type(" it", in: first)
        try gate.expectAnswer("ship it", in: [first, second], "finished typing")
        try await gate.finish(in: first, submit: submit)
    }

    @Test(
        "A gate that loses focus five times can be finished",
        arguments: Submit.allCases, Opening.allCases
    )
    func lostFocus(submit: Submit, opening: Opening) async throws {
        let gate = try await GateHarness.afterNight(opening)
        let window = try gate.window
        for _ in 0 ..< 5 {
            await gate.loseAndRegainFocus(window)
        }
        try await gate.type("ship it", in: window)
        try await gate.finish(in: window, submit: submit)
    }

    @Test(
        "Typing between lost focus and Space changes keeps one answer",
        arguments: Submit.allCases, Opening.allCases
    )
    func lostFocusAcrossSpaces(submit: Submit, opening: Opening) async throws {
        let gate = try await GateHarness.afterNight(opening)
        let first = try gate.window
        var typed = "a"
        try await gate.type("a", in: first)
        let second = try await gate.openSpace(leaving: [first])
        try gate.expectAnswer(typed, in: [first, second], "second Space opened")

        for round in 1 ... 5 {
            let here = round.isMultiple(of: 2) ? first : second
            let away = round.isMultiple(of: 2) ? second : first
            try await gate.goTo(here, leaving: [away])
            try gate.expectAnswer(typed, in: [first, second], "round \(round): arrived")
            await gate.loseAndRegainFocus(here)
            try gate.expectAnswer(typed, in: [first, second], "round \(round): refocused")
            try await gate.type("\(round)", in: here)
            typed += "\(round)"
            try gate.expectAnswer(typed, in: [first, second], "round \(round): typed")
        }
        try await gate.finish(in: second, submit: submit)
    }

    @Test(
        "Going on with no answer says what is missing and puts the cursor back",
        arguments: Submit.allCases
    )
    func nextAsksForTheAnswer(submit: Submit) async throws {
        let gate = try GateHarness()
        let window = try gate.window
        await gate.settle()
        try await gate.waitForCursor(in: gate.answerField(in: window))
        if submit == .press {
            window.makeFirstResponder(nil)
        }
        #expect(try !gate.shows("sunrise-reminder", in: window))

        try await gate.submit(submit, in: window)
        #expect(gate.model.sunriseRuntime.pageIndex == 0)
        #expect(try gate.shows("sunrise-reminder", in: window), "Next gave no reply")
        #expect(try gate.answerField(in: window).currentEditor() != nil, "The cursor is not back")
        let field = try gate.answerField(in: window)
        let answer = window.convertToScreen(field.convert(field.bounds, to: nil))
        #expect(
            try gate.frame(of: "sunrise-reminder", in: window).maxY < answer.minY,
            "The line covers the question"
        )

        try await gate.type("answered", in: window)
        #expect(try !gate.shows("sunrise-reminder", in: window))
        try await gate.finish(in: window, submit: submit)
    }
}
