import AppKit
@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import SwiftUI
import Testing

/// Unit tests for the live customization studio state, 24-hour time
/// scrubber resolution, undo/redo history, and model launch routing.
@MainActor
struct CustomizationStudioTests {
    private let calendar = Calendar(identifier: .gregorian)

    private var referenceDate: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 14, minute: 30))!
    }

    @Test("Scene and tray defaults cover all customization surfaces")
    func sceneAndTraySelection() {
        var state = CustomizationStudioState(scene: .today)
        #expect(state.scene == .today)
        #expect(state.activeTray == .sky)
        #expect(CustomizationScene.allCases == [.today, .warning, .lock, .sunrise, .screenSaver])
        #expect(CustomizationTray.allCases == [.sky, .layout, .type, .voice])

        state.scene = .sunrise
        state.activeTray = .voice
        #expect(state.scene == .sunrise)
        #expect(state.activeTray == .voice)
    }

    @Test("Time scrubber sweeps across morning, noon, dusk, and night then resets cleanly")
    func timeScrubberResolution() {
        var state = CustomizationStudioState(scene: .lock)
        let canonical = state.resolvedDate(near: referenceDate, calendar: calendar)
        #expect(calendar.component(.hour, from: canonical) == 21)
        #expect(calendar.component(.minute, from: canonical) == 41)

        state.scrubHour = 9.0
        let morning = state.resolvedHorizonFrame(near: referenceDate, calendar: calendar)
        state.scrubHour = 12.5
        let noon = state.resolvedHorizonFrame(near: referenceDate, calendar: calendar)
        state.scrubHour = 18.2
        let dusk = state.resolvedHorizonFrame(near: referenceDate, calendar: calendar)
        state.scrubHour = 21.7
        let night = state.resolvedHorizonFrame(near: referenceDate, calendar: calendar)

        #expect(noon.elevation > morning.elevation)
        #expect(morning.elevation > dusk.elevation)
        #expect(dusk.elevation > night.elevation)
        #expect(night.moonWeight > morning.moonWeight)

        state.scrubHour = nil
        #expect(state.resolvedDate(near: referenceDate, calendar: calendar) == canonical)
    }

    @Test("Undo and redo restore theme snapshots and clear redo on a new edit")
    func undoRedoStack() {
        var state = CustomizationStudioState(scene: .today)
        let base = RestAppearancePreferences()
        let desert = RestAppearancePreferences(palette: .warmAmber)
        let polar = RestAppearancePreferences(palette: .coolTwilight)

        #expect(!state.canUndo)
        #expect(!state.canRedo)

        state.recordBeforeChange(base)
        #expect(state.canUndo)
        let undone = state.undo(current: desert)
        #expect(undone == base)
        #expect(!state.canUndo)
        #expect(state.canRedo)

        let redone = state.redo(current: base)
        #expect(redone == desert)
        #expect(state.canUndo)
        #expect(!state.canRedo)

        _ = state.undo(current: desert)
        #expect(state.canRedo)
        state.recordBeforeChange(base)
        #expect(!state.canRedo)
        _ = state.undo(current: polar)
        #expect(state.canRedo)
    }

    @Test("openCustomizationStudio routes to Today and sets the initial scene")
    func openStudioFromModel() {
        let model = SetupModelFactory.model()
        #expect(!model.isCustomizingTheme)
        model.openCustomizationStudio(scene: .lock)
        #expect(model.isCustomizingTheme)
        #expect(model.customizationInitialScene == .lock)
        #expect(model.requestedWorkspaceSection == .today)
    }

    @Test("Today places Customize in the window toolbar and hides it while customizing")
    func todayCustomizeButtonLivesInWindowToolbar() {
        let model = SetupModelFactory.model()
        let frame = NSRect(x: 0, y: 0, width: 1080, height: 720)
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let host = NSHostingView(
            rootView: MainWindowView()
                .environment(model)
                .curfewTheme(model)
        )
        host.sceneBridgingOptions = [.toolbars, .title]
        window.contentView = host
        window.setContentSize(frame.size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect(hasCustomizeToolbarItem(in: window))
        #expect(customizeToolbarItemIsTrailing(in: window, width: frame.width))

        model.isCustomizingTheme = true
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect(!hasCustomizeToolbarItem(in: window))

        model.isCustomizingTheme = false
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect(hasCustomizeToolbarItem(in: window))

        model.requestedWorkspaceSection = .schedule
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect(!hasCustomizeToolbarItem(in: window))
    }

    private func findCustomizeToolbarItem(in window: NSWindow)
        -> (index: Int, item: NSToolbarItem)? {
        guard let items = window.toolbar?.items else { return nil }
        for (index, item) in items.enumerated() {
            if item.label == "Customize" {
                return (index, item)
            }
            if let view = item.view, containsAccessibilityIdentifier("today-customize", in: view) {
                return (index, item)
            }
        }
        return nil
    }

    private func hasCustomizeToolbarItem(in window: NSWindow) -> Bool {
        findCustomizeToolbarItem(in: window) != nil
    }

    private func customizeToolbarItemIsTrailing(in window: NSWindow, width: CGFloat) -> Bool {
        guard let items = window.toolbar?.items,
              let match = findCustomizeToolbarItem(in: window) else { return false }
        if let view = match.item.view {
            let rect = view.convert(view.bounds, to: nil)
            if rect.width > 0, rect.midX > width / 2 {
                return true
            }
        }
        return items[..<match.index].contains { item in
            item.itemIdentifier == .flexibleSpace ||
                item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("flexible") ||
                item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("spacer")
        }
    }

    private func containsAccessibilityIdentifier(_ identifier: String, in view: NSView) -> Bool {
        if view.accessibilityIdentifier() == identifier {
            return true
        }
        return view.subviews.contains { containsAccessibilityIdentifier(identifier, in: $0) }
    }
}
