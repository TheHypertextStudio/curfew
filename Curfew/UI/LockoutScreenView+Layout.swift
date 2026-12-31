import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension LockoutScreenView {
    /// Fits the clock font size directly to the preset column so
    /// ``HorizonClockView`` renders at `1.0x` with zero hidden line-box air.
    static func fittedClockSize(
        for date: Date? = nil,
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        compact: Bool,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let baseClock = min(size.width * 0.14, size.height * 0.22)
        let usesSidePanel = compact
            && (preset == .cornerAnchor || preset == .quietSplit)
            && size.width >= 900
        let clockScale: CGFloat = compact && !usesSidePanel ? 0.64 : (usesSidePanel ? 0.68 : 1.0)
        let preferred = baseClock * clockScale
        let maxColumn: CGFloat = switch preset {
        case .cornerAnchor, .quietSplit: max(180, size.width * 0.40)
        case .editorialLeft: max(220, size.width * 0.62)
        case .centered: max(240, size.width * 0.78)
        }
        let sample = date ?? Date(timeIntervalSince1970: 1_800_000_000)
        let parts = LockClockText.parts(sample)
        let period = parts.first(where: \.isPeriod)?.text
        return HorizonOpticalMetrics.fittedClockFontSize(
            numerals: LockClockText.numerals(sample), period: period,
            maxWidth: maxColumn, preferredSize: preferred, style: style
        )
    }

    /// Constraint-based layout frames for Lockout; clock and headline share one
    /// `hero` stack so ink-to-ink spacing holds at every window size.
    static func sceneFrames(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        compact: Bool,
        showsUnlockLine: Bool = false,
        clockStyle: RestAppearancePreferences.ClockStyle = .rounded,
        safeInsets: HorizonSceneLayout.Insets = .zero,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let effectiveClock = fittedClockSize(
            in: size, preset: preset, compact: compact, style: clockStyle
        )
        let usesSidePanel = compact && size.width >= 900
            && (preset == .cornerAnchor || preset == .quietSplit)
        let clockHeight = HorizonOpticalMetrics.opticalHeroHeight(
            fontSize: effectiveClock, style: clockStyle
        )
        let headlineSize = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: effectiveClock)
        let lockupGap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: effectiveClock, subtitleSize: headlineSize, style: clockStyle
        )
        let headlineHeight = HorizonOpticalMetrics.opticalTaglineHeight(
            fontSize: headlineSize,
            extraLines: showsUnlockLine && !compact ? 26 : 0
        ) + HorizonOpticalMetrics.glyphMetrics(fontSize: headlineSize).topDeadSpace
        let heroWidth = min(
            size.width * (usesSidePanel ? 0.44 : 0.72), max(effectiveClock * 2.9, 340)
        )
        let panelSize = compact
            ? CGSize(
                width: min(520, size.width * 0.88),
                height: usesSidePanel
                    ? min(740, size.height * 0.86) : min(620, size.height * 0.72)
            )
            : .zero
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size, safeInsets: safeInsets, dynamicTypeScale: dynamicTypeScale,
            preset: preset, displayGap: lockupGap,
            slots: HorizonSceneSlots(
                hero: CGSize(
                    width: max(heroWidth, 260),
                    height: clockHeight + lockupGap + headlineHeight
                ),
                panel: panelSize,
                footer: compact ? .zero : CGSize(width: min(460, size.width * 0.8), height: 42)
            )
        ))
    }
}
