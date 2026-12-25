import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// One off-screen display, the real stage and a model with two pages: a text
/// question and a rating.
@MainActor
final class GateHarness {
    let rig = StageRig()
    let model: CurfewAppModel
    let stage: CurfewStage
    private var seen: [NSWindow] = []

    /// Far from any real display, so nothing here can cover a screen.
    static let mainDisplay = RestDisplay(
        id: 1, frame: NSRect(x: -40000, y: -40000, width: 1440, height: 900)
    )
    static let secondDisplay = RestDisplay(
        id: 2, frame: NSRect(x: -36000, y: -40000, width: 1920, height: 1080)
    )

    init(
        displays: [RestDisplay] = [mainDisplay], follow: Bool = true,
        reflections: MemoryReflections? = nil
    ) throws {
        rig.displays = displays
        self.model = try SunriseGateTests().makeModel(reflections: reflections)
        self.stage = CurfewStage(environment: rig.environment)
        if follow {
            stage.follow(model)
        }
    }

    deinit {
        MainActor.assumeIsolated {
            for window in seen {
                window.orderOut(nil)
            }
        }
    }

    /// Puts the model in the enforced night.
    func lock() {
        model.started = true
        model.reflectionState.isDaybreakPresented = false
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .lockout, minutesRemaining: 0,
            canRequestExtension: false, lockDate: SunriseGateTests.localDate(19, 8),
            unlockDate: SunriseGateTests.localDate(20, 6)
        )
    }

    /// The night first, then the morning in the window the night made.
    static func afterNight(
        _ opening: SunriseGateInteractionTests.Opening
    ) async throws -> GateHarness {
        let gate = try GateHarness(follow: false)
        let model = gate.model
        gate.lock()
        gate.stage.follow(model)
        await gate.settle()
        let night = try gate.window
        try #require(gate.stage.coveringPresentation.beat.scene.isCurfew)

        SunriseGateTests().working(model)
        switch opening {
        case .flag:
            model.reflectionState.isDaybreakPresented = true
        case .phaseChange:
            model.reflectionState.gatesResolvedToday = []
            model.evaluateReflectionGates(previousPhase: .locked)
        }
        await gate.settle()
        try #require(model.beat.isSunrise)
        let morning = try gate.window
        try #require(morning === night, "The morning must reuse the night's window")
        return gate
    }

    /// The covering window on the Space the person is on.
    var window: NSWindow {
        get throws { try window(on: 1) }
    }

    func window(on display: CGDirectDisplayID) throws -> NSWindow {
        let window = try #require(stage.coveringWindows[display])
        if !seen.contains(where: { $0 === window }) {
            window.alphaValue = 0
            seen.append(window)
        }
        return window
    }

    private var draftText: String? {
        guard let id = model.sunriseRuntime.pages.first?.prompt?.id,
              case .text(let text) = model.reflectionState.morningDraft.values[id]
        else { return nil }
        return text
    }

    /// Lets observation, SwiftUI's tasks and its transitions run.
    func settle(_ milliseconds: Int = 450) async {
        for _ in 0 ..< 3 {
            try? await Task.sleep(for: .milliseconds(milliseconds / 3))
            for window in seen {
                window.contentView?.layoutSubtreeIfNeeded()
            }
        }
        for window in seen {
            #expect(!window.isVisible, "A test window reached the screen")
        }
    }

    // MARK: - Spaces and focus

    func openSpace(leaving: [NSWindow]) async throws -> NSWindow {
        rig.offSpace = Set(leaving.map(ObjectIdentifier.init))
        stage.check()
        let window = try window
        try #require(!leaving.contains { $0 === window }, "The new Space needs its own window")
        await settle()
        return window
    }

    func goTo(_ window: NSWindow, leaving: [NSWindow]) async throws {
        rig.offSpace = Set(leaving.map(ObjectIdentifier.init))
        stage.check()
        await settle()
        let current = try self.window
        try #require(current === window)
    }

    func loseAndRegainFocus(_ window: NSWindow) async {
        window.resignKey()
        window.resignMain()
        rig.isActive = false
        rig.keyWindow = nil
        rig.focusCenter.post(name: NSApplication.didResignActiveNotification, object: nil)
        await settle(90)
        window.becomeMain()
        window.becomeKey()
        stage.check()
        await settle(90)
    }

    // MARK: - Answering

    func answerField(in window: NSWindow) throws -> NSTextField {
        let content = try #require(window.contentView)
        let editable = Self.views(in: content).compactMap { $0 as? NSTextField }
            .first { $0.isEditable }
        return try #require(editable, "No editable field in the window")
    }

    /// Waits for the field to have the cursor, running the stage's regular
    /// check each second as the app does. A busy test run can delay both.
    func waitForCursor(in field: NSTextField) async {
        for _ in 0 ..< 10 {
            for _ in 0 ..< 10 where field.currentEditor() == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard field.currentEditor() == nil else { return }
            stage.check()
        }
    }

    func type(_ text: String, in window: NSWindow) async throws {
        let field = try answerField(in: window)
        await waitForCursor(in: field)
        // Keys go to the first responder, so a person's typing is lost here.
        // Focus the field anyway to learn whether the rest still works.
        #expect(field.currentEditor() != nil, "The answer field lost focus before \"\(text)\"")
        if field.currentEditor() == nil {
            try #require(window.makeFirstResponder(field))
        }
        let editor = try #require(field.currentEditor() as? NSTextView)
        let end = (editor.string as NSString).length
        editor.setSelectedRange(NSRange(location: end, length: 0))
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await settle()
        #expect(
            model.canAdvanceSunrise,
            "Typed, but the gate cannot advance: field \(field.stringValue), draft \(draftText ?? "nil")"
        )
    }

    /// The draft, each window's field and its live editor all read `text`.
    func expectAnswer(_ text: String, in windows: [NSWindow], _ step: String) throws {
        #expect(draftText == text, "\(step): the draft")
        for (index, window) in windows.enumerated() {
            let field = try answerField(in: window)
            #expect(field.stringValue == text, "\(step): window \(index + 1)'s field")
            if let editor = field.currentEditor() {
                #expect(editor.string == text, "\(step): window \(index + 1)'s editor")
            }
        }
    }

    /// Next, a rating of 4, then "Start the day".
    func finish(
        in window: NSWindow, submit: SunriseGateInteractionTests.Submit
    ) async throws {
        try #require(model.sunriseRuntime.pages.count == 2)
        try #require(model.canAdvanceSunrise)
        try await self.submit(submit, in: window)
        try #require(model.sunriseRuntime.pageIndex == 1, "The first page did not advance")
        try await press("4 out of 5", in: window)
        let ratingID = try #require(model.currentSunrisePage?.prompt?.id)
        #expect(
            model.reflectionState.morningDraft.values[ratingID] == .rating(value: 4, scale: 5),
            "The rating was not recorded"
        )
        try await self.submit(submit, in: window)
        #expect(!model.reflectionState.isDaybreakPresented, "The gate is still up")
    }

    func submit(
        _ submit: SunriseGateInteractionTests.Submit, in window: NSWindow
    ) async throws {
        switch submit {
        case .press:
            try await press("sunrise-start", in: window)
        case .returnKey:
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil,
                characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36
            ))
            // NSApplication offers a key to the window's key equivalents
            // before it sends it to the first responder.
            if !window.performKeyEquivalent(with: event) {
                window.sendEvent(event)
            }
            await settle()
        }
    }

    func shows(_ name: String, in window: NSWindow) throws -> Bool {
        try Self.element(named: name, in: #require(window.contentView)) != nil
    }

    /// Where VoiceOver finds the element, in screen coordinates.
    func frame(of name: String, in window: NSWindow) throws -> NSRect {
        let content = try #require(window.contentView)
        let element = try #require(
            Self.element(named: name, in: content), "No element named \(name)"
        )
        return try #require(element.value(forKey: "accessibilityFrame") as? NSRect)
    }

    private func press(_ name: String, in window: NSWindow) async throws {
        let content = try #require(window.contentView)
        Self.exposeAccessibility()
        await settle(90)
        try Self.press(name, in: content)
        await settle()
    }

    static func press(_ name: String, in root: NSView) throws {
        let element = try #require(element(named: name, in: root), "No element named \(name)")
        // The waiting button shares the live button's identifier. Pressing it
        // only asks for the answer, so the caller's check for a new page fails.
        element.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    // MARK: - Finding things

    private static func views(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(views)
    }

    /// SwiftUI builds its accessibility tree only for an assistive app, which
    /// this attribute announces.
    static func exposeAccessibility() {
        NSApp.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"),
            with: true as NSNumber, with: "AXEnhancedUserInterface"
        )
    }

    /// The last element with this identifier or label.
    /// The last, because an outgoing page's elements come first while its
    /// transition ends. SwiftUI's nodes answer the accessibility selectors
    /// without conforming to `NSAccessibilityProtocol`, so this asks by key.
    private static func element(named name: String, in root: NSObject) -> NSObject? {
        func value(_ key: String, of object: NSObject) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }
        var found: NSObject?
        var stack = [root]
        var visited = 0
        while let next = stack.popLast(), visited < 5000 {
            visited += 1
            if value("accessibilityIdentifier", of: next) as? String == name
                || value("accessibilityLabel", of: next) as? String == name {
                found = next
            }
            let children = value("accessibilityChildren", of: next) as? [Any] ?? []
            stack.append(contentsOf: children.compactMap { $0 as? NSObject }.reversed())
        }
        return found
    }
}
