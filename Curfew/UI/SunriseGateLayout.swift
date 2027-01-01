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
        var date: Date?
    }

    /// The headline as VoiceOver reads it without a trailing full stop.
    static func spokenHeadline(_ headline: String) -> String {
        headline.hasSuffix(".") ? String(headline.dropLast()) : headline
    }

    /// Scales Sunrise's clock and headline proportionally from viewport height.
    static func heroSizes(for size: CGSize) -> (clock: CGFloat, headline: CGFloat) {
        let clock = min(54, max(36, (size.height * 0.062).rounded()))
        let headline = min(68, max(44, (clock * 1.25).rounded()))
        return (clock, headline)
    }

    /// Constraint-based layout frames for Sunrise across all four presets.
    static func sceneFrames(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        safeInsets: HorizonSceneLayout.Insets = .zero,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let sizes = heroSizes(for: size)
        let gap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: sizes.clock, subtitleSize: sizes.headline
        )
        let heroWidth = min(560, size.width * 0.72)
        let heroHeight = min(210, max(150, size.height * 0.25))
        let panelWidth = min(680, size.width * 0.84)
        let panelHeight = min(260, max(196, size.height * 0.32))
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size,
            safeInsets: safeInsets,
            dynamicTypeScale: dynamicTypeScale,
            preset: preset,
            displayGap: gap,
            slots: HorizonSceneSlots(
                hero: CGSize(width: heroWidth, height: heroHeight),
                panel: CGSize(width: panelWidth, height: panelHeight)
            )
        ))
    }
}
