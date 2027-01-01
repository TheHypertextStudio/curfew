import CurfewAtmosphere
import CurfewKit
import Foundation

/// The theme the person chose in Settings > Rest screen: a sky palette, a
/// clock style and a voice. Every surface reads these, so a change in the
/// editor shows everywhere at once.
@MainActor
extension CurfewAppModel {
    /// Everything Curfew says, in the chosen voice with the person's own
    /// words laid over it.
    var voice: VoicePack {
        restAppearance.voicePack
    }

    /// The sky every surface draws: Today, the lock, Sunrise and setup.
    var horizonPalette: HorizonPalette {
        HorizonPalette(restAppearance.palette)
    }

    /// Changes the theme through a draft, keeping every other choice.
    func updateTheme(_ change: (inout RestAppearanceDraft) -> Void) {
        var draft = RestAppearanceDraft(restAppearance)
        change(&draft)
        let updated = draft.preferences
        if updated != restAppearance {
            restAppearance = updated
        }
    }

    /// Whether the in-place Liquid Glass customization studio covers Today.
    var isCustomizingTheme: Bool {
        get { restRuntime.isCustomizingTheme }
        set { restRuntime.isCustomizingTheme = newValue }
    }

    /// Scene selected when the customization studio opens.
    var customizationInitialScene: CustomizationScene {
        get { restRuntime.customizationInitialScene }
        set { restRuntime.customizationInitialScene = newValue }
    }

    /// Opens the in-place Horizon customization studio over Today on `scene`.
    func openCustomizationStudio(scene: CustomizationScene = .today) {
        customizationInitialScene = scene
        isCustomizingTheme = true
        requestWorkspaceNavigation(to: .today)
    }
}
