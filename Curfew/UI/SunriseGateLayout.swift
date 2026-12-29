import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension SunriseGateView {
    /// A still page for previews: nothing takes focus, nothing can be pressed,
    /// nothing is answered or recorded.
    struct Preview {
        let page: SunriseGatePage?
        let isLastPage: Bool
        var isNoteExpanded = false
    }

    /// The headline as VoiceOver reads it without a trailing full stop.
    static func spokenHeadline(_ headline: String) -> String {
        headline.hasSuffix(".") ? String(headline.dropLast()) : headline
    }

    /// Constraint-based layout frames for Sunrise across all four presets.
    static func sceneFrames(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let heroWidth = min(560, size.width * 0.72)
        let heroHeight = min(196, max(152, size.height * 0.25))
        let panelWidth = min(680, size.width * 0.84)
        let panelHeight = min(270, max(210, size.height * 0.34))
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size,
            dynamicTypeScale: dynamicTypeScale,
            preset: preset,
            slots: HorizonSceneSlots(
                hero: CGSize(width: heroWidth, height: heroHeight),
                panel: CGSize(width: panelWidth, height: panelHeight)
            )
        ))
    }
}
