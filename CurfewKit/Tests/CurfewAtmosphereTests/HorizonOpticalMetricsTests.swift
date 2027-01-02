import CoreGraphics
@testable import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

/// Tests for CoreText optical glyph measurements, concentric corner math,
/// Dynamic Type slot sizing, and tight `displayGap` separation in
/// ``HorizonSceneLayout``.
struct HorizonOpticalMetricsTests {
    @Test(
        "Glyph metrics expose real cap height and unused bottom descender air",
        arguments: RestAppearancePreferences.ClockStyle.allCases
    )
    func glyphMetricsByClockStyle(style: RestAppearancePreferences.ClockStyle) {
        let fontSize: CGFloat = 160
        let metrics = HorizonOpticalMetrics.glyphMetrics(fontSize: fontSize, style: style)
        #expect(metrics.capHeight > fontSize * 0.55)
        #expect(metrics.capHeight < metrics.lineHeight)
        #expect(metrics.bottomDeadSpace > fontSize * 0.10)
        #expect(HorizonOpticalMetrics.opticalHeroHeight(fontSize: fontSize, style: style)
            < fontSize * 0.85)
    }

    @Test("Concentric radii subtract inset and clamp at zero")
    func concentricRadiusMath() {
        #expect(HorizonOpticalMetrics.concentricRadius(outer: 24, inset: 12) == 12)
        #expect(HorizonOpticalMetrics.concentricRadius(outer: 26, inset: 14) == 12)
        #expect(HorizonOpticalMetrics.concentricRadius(outer: 16, inset: 20) == 0)
    }

    @Test("One Thing slot height scales monotonically with Dynamic Type")
    func oneThingHeightScaling() {
        let standard = HorizonOpticalMetrics.oneThingSlotHeight(
            fontSize: 19, dynamicTypeScale: 1.0
        )
        let doubled = HorizonOpticalMetrics.oneThingSlotHeight(
            fontSize: 19, dynamicTypeScale: 2.0
        )
        #expect(standard >= 68)
        #expect(doubled >= 110)
        #expect(doubled > standard)
    }

    @Test(
        "HorizonSceneLayout honors tight displayGap between hero and supporting",
        arguments: RestAppearancePreferences.SceneLayout.allCases
    )
    func layoutHonorsDisplayGap(preset: RestAppearancePreferences.SceneLayout) {
        let frames = HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: CGSize(width: 1440, height: 900),
            preset: preset,
            displayGap: 12,
            slots: HorizonSceneSlots(
                hero: CGSize(width: 420, height: 120),
                supporting: CGSize(width: 360, height: 36),
                actions: CGSize(width: 320, height: 46),
                oneThing: CGSize(width: 380, height: 76)
            )
        ))
        let measured = frames.supporting.minY - frames.hero.maxY
        #expect(abs(measured - 12) < 0.5, "\(preset): expected 12pt displayGap, got \(measured)")
    }

    @Test(
        "fittedClockFontSize keeps preferred size when roomy and shrinks to fit narrow columns",
        arguments: RestAppearancePreferences.ClockStyle.allCases
    )
    func fittedClockFontSizeFitsWidth(style: RestAppearancePreferences.ClockStyle) {
        let roomy = HorizonOpticalMetrics.fittedClockFontSize(
            numerals: "9:41", period: "PM", maxWidth: 900, preferredSize: 160, style: style
        )
        #expect(roomy == 160)

        let tight = HorizonOpticalMetrics.fittedClockFontSize(
            numerals: "9:41", period: "PM", maxWidth: 260, preferredSize: 160, style: style
        )
        #expect(tight < 160)
        #expect(tight >= 24)
        let tighter = HorizonOpticalMetrics.fittedClockFontSize(
            numerals: "9:41", period: "PM", maxWidth: 160, preferredSize: 160, style: style
        )
        #expect(tighter < tight)

        for sample in ["10:04", "12:00"] {
            let fitted = HorizonOpticalMetrics.fittedClockFontSize(
                numerals: sample, period: "PM", maxWidth: 490, preferredSize: 170, style: style
            )
            let width = HorizonOpticalMetrics.clockWidth(
                numerals: sample, period: "PM", fontSize: fitted, style: style
            )
            #expect(
                width <= 490,
                "\(style) \(sample) at \(fitted)pt measured \(width)pt > 490pt"
            )
        }
    }

    @Test(
        "clockWidth uses tabular digits and accounts for the AM/PM period",
        arguments: RestAppearancePreferences.ClockStyle.allCases
    )
    func clockWidthAccountsForTabularDigitsAndPeriod(style: RestAppearancePreferences.ClockStyle) {
        let narrow = HorizonOpticalMetrics.clockWidth(
            numerals: "11:11", period: "PM", fontSize: 160, style: style
        )
        let wide = HorizonOpticalMetrics.clockWidth(
            numerals: "10:04", period: "PM", fontSize: 160, style: style
        )
        let noPeriod = HorizonOpticalMetrics.clockWidth(
            numerals: "10:04", period: nil, fontSize: 160, style: style
        )
        #expect(
            abs(narrow - wide) < 2,
            "\(style): expected tabular digits, got \(narrow) vs \(wide)"
        )
        #expect(wide > noPeriod + 30)
        #expect(wide > 160 * 2.8)
    }

    @Test(
        "clockBottomDeadSpace respects curved numeral overshoot across clock styles",
        arguments: RestAppearancePreferences.ClockStyle.allCases
    )
    func clockBottomDeadSpaceRespectsOvershoot(style: RestAppearancePreferences.ClockStyle) {
        let size: CGFloat = 160
        let full = HorizonOpticalMetrics.glyphMetrics(fontSize: size, style: style).bottomDeadSpace
        let trimmed = HorizonOpticalMetrics.clockBottomDeadSpace(
            sample: "9:41", fontSize: size, style: style
        )
        #expect(trimmed > 0)
        #expect(trimmed <= full)
    }

    @Test("Proportional display subtitle sizes scale monotonically without collapsing")
    func proportionalSubtitleScales() {
        let lockSmall = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: 84)
        let lockSide = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: 134)
        let lockFull = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: 175)
        #expect(lockSmall >= 26)
        #expect(lockSide >= 134 * 0.24)
        #expect(lockFull > lockSide)
        #expect(lockFull <= 48)

        let lineSmall = HorizonOpticalMetrics.todayLineSize(forNumeralSize: 99)
        let lineFull = HorizonOpticalMetrics.todayLineSize(forNumeralSize: 150)
        #expect(lineSmall >= 17)
        #expect(lineFull >= 24)
        #expect(lineFull > lineSmall)

        let oneSmall = HorizonOpticalMetrics.todayOneThingSize(forNumeralSize: 99)
        let oneFull = HorizonOpticalMetrics.todayOneThingSize(forNumeralSize: 150)
        #expect(oneSmall >= 18)
        #expect(oneFull > oneSmall)
    }

    @Test(
        "displayToSubtitleGap preserves 24...54pt visible ink-to-ink breathing room",
        arguments: RestAppearancePreferences.ClockStyle.allCases
    )
    func displayToSubtitleGapRhythm(style: RestAppearancePreferences.ClockStyle) {
        for clockSize: CGFloat in [100, 150, 190] {
            let subtitleSize = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: clockSize)
            let gap = HorizonOpticalMetrics.displayToSubtitleGap(
                clockSize: clockSize, subtitleSize: subtitleSize, style: style
            )
            let subtitleTop = HorizonOpticalMetrics.glyphMetrics(
                fontSize: subtitleSize, style: .rounded
            ).topDeadSpace
            let inkGap = gap + subtitleTop
            #expect(inkGap >= 24, "\(style) at \(clockSize): inkGap \(inkGap) too tight")
            #expect(inkGap <= 54, "\(style) at \(clockSize): inkGap \(inkGap) too wide")
        }
    }
}
