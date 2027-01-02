import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension LockoutScreenView {
    private static func maxHeroWidth(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        compact: Bool,
        safeInsets: HorizonSceneLayout.Insets = .zero
    ) -> CGFloat {
        let margin = HorizonSceneLayout.baseMargin(for: size)
        let contentWidth = max(
            180, size.width - 2 * margin - safeInsets.leading - safeInsets.trailing
        )
        let usesSidePanel = compact && size.width >= 900
            && (preset == .cornerAnchor || preset == .quietSplit)
        if usesSidePanel {
            return (contentWidth * 0.44).rounded(.down)
        }
        return switch preset {
        case .cornerAnchor, .quietSplit: (contentWidth * 0.40).rounded(.down)
        case .editorialLeft: (contentWidth * 0.62).rounded(.down)
        case .centered: (contentWidth * 0.72).rounded(.down)
        }
    }

    private static func wideClockParts(for date: Date?) -> (numerals: String, period: String?) {
        let sample = date ?? Date(timeIntervalSince1970: 1_800_000_000)
        let parts = LockClockText.parts(sample)
        let actual = LockClockText.numerals(sample)
        let numerals = actual.count >= 5 ? actual : "12:00"
        let period = parts.first(where: \.isPeriod).map { $0.text.count > 2 ? $0.text : "PM" }
        return (numerals, period)
    }

    /// Fits the clock font size directly to the preset column so
    /// ``HorizonClockView`` renders at `1.0x` with zero hidden line-box air.
    static func fittedClockSize(
        for date: Date? = nil,
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        compact: Bool,
        style: RestAppearancePreferences.ClockStyle = .rounded,
        safeInsets: HorizonSceneLayout.Insets = .zero
    ) -> CGFloat {
        let baseClock = min(size.width * 0.14, size.height * 0.22)
        let usesSidePanel = compact
            && (preset == .cornerAnchor || preset == .quietSplit)
            && size.width >= 900
        let clockScale: CGFloat = compact && !usesSidePanel ? 0.64 : (usesSidePanel ? 0.68 : 1.0)
        let preferred = baseClock * clockScale
        let maxColumn = maxHeroWidth(
            in: size, preset: preset, compact: compact, safeInsets: safeInsets
        )
        let clock = wideClockParts(for: date)
        return HorizonOpticalMetrics.fittedClockFontSize(
            numerals: clock.numerals, period: clock.period,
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
            in: size, preset: preset, compact: compact, style: clockStyle, safeInsets: safeInsets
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
        let maxColumn = maxHeroWidth(
            in: size, preset: preset, compact: compact, safeInsets: safeInsets
        )
        let clock = wideClockParts(for: nil)
        let clockWidth = HorizonOpticalMetrics.clockWidth(
            numerals: clock.numerals, period: clock.period,
            fontSize: effectiveClock, style: clockStyle
        )
        let heroWidth = min(maxColumn, max(clockWidth, effectiveClock * 2.9, 340))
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
