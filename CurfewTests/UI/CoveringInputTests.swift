import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Which covering window has the answer field's focus when there are several,
/// and leaving a gate by holding Escape, both in the windows the stage makes.
@Suite(.oneGateAtATime)
@MainActor
struct CoveringInputTests {
    // MARK: - Focus

    @Test("With two displays, only the window with the keyboard focuses its field")
    func oneFieldPerKeyboard() async throws {
        let gate = try GateHarness(displays: [GateHarness.mainDisplay, GateHarness.secondDisplay])
        let first = try gate.window(on: 1)
        let second = try gate.window(on: 2)
        await gate.settle()
        #expect(gate.rig.keyWindow == ObjectIdentifier(first))
        try await gate.waitForCursor(in: gate.answerField(in: first))
        #expect(try gate.answerField(in: first).currentEditor() != nil)
        #expect(try gate.answerField(in: second).currentEditor() == nil)

        // The person clicks the other display.
        gate.rig.keyWindow = ObjectIdentifier(second)
        first.resignKey()
        second.becomeKey()
        await gate.settle()
        try await gate.waitForCursor(in: gate.answerField(in: second))
        #expect(try gate.answerField(in: second).currentEditor() != nil)
        #expect(try gate.answerField(in: first).currentEditor() == nil)
    }

    @Test("A display connected while typing does not take the field's focus")
    func newDisplayKeepsFocus() async throws {
        let gate = try GateHarness()
        let first = try gate.window
        await gate.settle()
        try await gate.type("ship", in: first)

        gate.rig.displays.append(GateHarness.secondDisplay)
        gate.rig.focusCenter.post(
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        let second = try gate.window(on: 2)
        await gate.settle()
        #expect(try gate.answerField(in: second).currentEditor() == nil)
        try await gate.type(" it", in: first)
        try gate.expectAnswer("ship it", in: [first, second], "second display connected")
    }

    @Test("A new Space's window leaves focus alone when the person has already gone back")
    func newSpaceKeepsFocus() async throws {
        let gate = try GateHarness()
        let first = try gate.window
        await gate.settle()
        try await gate.type("ship", in: first)

        // Back again before the new window's field would first ask for focus.
        gate.rig.offSpace = [ObjectIdentifier(first)]
        gate.stage.check()
        let second = try gate.window
        try #require(second !== first)
        try await gate.goTo(first, leaving: [second])
        #expect(try gate.answerField(in: second).currentEditor() == nil)
        try await gate.type(" it", in: first)
        try gate.expectAnswer("ship it", in: [first, second], "back on the first Space")
    }

    @Test("A field that loses the cursor while its window keeps the keyboard gets it back")
    func lostCursorReturns() async throws {
        let gate = try GateHarness()
        let window = try gate.window
        await gate.settle()
        try await gate.type("ship", in: window)

        window.makeFirstResponder(nil)
        await gate.settle()
        let field = try gate.answerField(in: window)
        try #require(field.currentEditor() == nil)
        #expect(gate.rig.keyWindow == ObjectIdentifier(window))

        await gate.waitForCursor(in: field)
        let editor = try #require(field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: 4, length: 0))
        try await gate.type(" it", in: window)
        try gate.expectAnswer("ship it", in: [window], "cursor returned")
    }

    // MARK: - Holding Escape

    @Test("Holding Escape closes Sunrise and saves no reflection")
    func escapeLeavesSunrise() async throws {
        let reflections = MemoryReflections()
        let gate = try GateHarness(reflections: reflections)
        let window = try gate.window
        await gate.settle()
        try await gate.type("ship it", in: window)

        try await holdEscape(in: window)
        #expect(!gate.model.reflectionState.isDaybreakPresented)
        #expect(gate.model.reflectionState.gatesResolvedToday.contains(.morning))
        #expect(gate.model.beat == .offstage)
        #expect(reflections.entries.isEmpty)
    }

    @Test("Escape let go early leaves Sunrise up")
    func escapeTapKeepsSunrise() async throws {
        let gate = try GateHarness()
        let window = try gate.window
        await gate.settle()
        try await holdEscape(in: window, for: .milliseconds(300))
        try await Task.sleep(for: .seconds(EscapeHold.duration))
        #expect(gate.model.beat.isSunrise)
    }

    @Test("Holding Escape closes an evening carried past the unlock and saves nothing")
    func escapeLeavesEvening() async throws {
        let reflections = MemoryReflections()
        let gate = try GateHarness(follow: false, reflections: reflections)
        let prompt = ReflectionPrompt(text: "What would you leave for tomorrow?", kind: .text)
        gate.model.reflectionState.isDaybreakPresented = false
        gate.model.reflectionState.eveningDraft = ReflectionDraft(prompts: [prompt])
        gate.model.reflectionState.eveningDraft.values[prompt.id] = .text("the retry test")
        gate.model.reflectionState.isEveningReflectionPending = true
        try #require(gate.model.beat.isEvening)
        gate.stage.follow(gate.model)
        let window = try gate.window
        await gate.settle()

        try await holdEscape(in: window)
        #expect(!gate.model.reflectionState.isEveningReflectionPending)
        #expect(!gate.model.beat.isEvening)
        #expect(reflections.entries.isEmpty)
    }

    @Test("Holding Escape does nothing during the night")
    func escapeKeepsNight() async throws {
        let gate = try GateHarness(follow: false)
        gate.lock()
        gate.model.reflectionState.isEveningReflectionPending = true
        gate.stage.follow(gate.model)
        let window = try gate.window
        await gate.settle()

        let before = gate.model.beat
        try #require(before.scene.isCurfew)
        try await holdEscape(in: window)
        #expect(gate.model.beat == before)
        #expect(gate.model.reflectionState.isEveningReflectionPending)
        #expect(gate.rig.covering(gate.stage) == [1])
    }

    // MARK: - Input log

    @Test("A click is logged as on a control or on the background")
    func clicksAreTold() async throws {
        let gate = try GateHarness()
        let window = try gate.window
        await gate.settle()
        let field = try gate.answerField(in: window)
        let onField = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
        let log = try #require((window as? OverlayPanel)?.inputLog)
        try await Task.sleep(for: .seconds(CoveringInputLog.minimumInterval))
        for point in [onField, NSPoint(x: 5, y: 895), NSPoint(x: 5, y: 5)] {
            try window.sendEvent(#require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1
            )))
        }
        log.update()
        let line = try #require(gate.rig.inputLines.last)
        #expect(line.contains("clicks 1 on controls, 2 on background"))
        #expect(line.contains("key display 1"))
    }

    @Test("The enforced night writes no input log")
    func nightIsNotLogged() async throws {
        let gate = try GateHarness(follow: false)
        gate.lock()
        gate.stage.follow(gate.model)
        let window = try gate.window
        await gate.settle()
        #expect((window as? OverlayPanel)?.inputLog == nil)
        #expect(gate.rig.inputLines.isEmpty)
    }

    private func holdEscape(
        in window: NSWindow, for duration: Duration = .seconds(EscapeHold.duration + 0.3)
    ) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            try window.sendEvent(#require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
                keyCode: EscapeHold.escapeKeyCode
            )))
            if type == .keyDown {
                try await Task.sleep(for: duration)
            }
        }
    }
}
