@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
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
}
