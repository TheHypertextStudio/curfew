@testable import Curfew
import Testing

/// Verifies that color-coded status indicators surface explicit non-color cues
/// when macOS Differentiate Without Color is enabled.
struct DifferentiateWithoutColorTests {
    @Test("Settings detail tones supply explicit symbol and prefix cues")
    func settingsToneCue() {
        #expect(
            SettingsDetailTone.warning.accessibilityCue(differentiateWithoutColor: false)
                == SettingsDetailCue(symbolName: "exclamationmark.triangle.fill", prefix: nil)
        )
        #expect(
            SettingsDetailTone.warning.accessibilityCue(differentiateWithoutColor: true)
                == SettingsDetailCue(
                    symbolName: "exclamationmark.triangle.fill",
                    prefix: "Warning:"
                )
        )
        #expect(
            SettingsDetailTone.locked.accessibilityCue(differentiateWithoutColor: true)
                == SettingsDetailCue(symbolName: "lock.fill", prefix: "Locked:")
        )
        #expect(
            SettingsDetailTone.secondary.accessibilityCue(differentiateWithoutColor: true)
                == nil
        )
    }

    @Test("Journal offset bars expose direction markers when color is suppressed")
    func journalOffsetCue() {
        #expect(JournalOffsetCue.direction(for: nil) == .none)
        #expect(JournalOffsetCue.direction(for: 0) == .onTime)
        #expect(JournalOffsetCue.direction(for: -12) == .early)
        #expect(JournalOffsetCue.direction(for: 18) == .over)
        #expect(JournalOffsetCue.symbolName(for: -12) == "arrow.left")
        #expect(JournalOffsetCue.symbolName(for: 18) == "arrow.right")
        #expect(JournalOffsetCue.symbolName(for: 0) == "minus")
        #expect(JournalOffsetCue.symbolName(for: nil) == nil)
    }
}
