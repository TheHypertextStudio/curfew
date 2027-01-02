import AppKit
import CoreGraphics
import CoreText
import CurfewKit
import Foundation

/// Measured CoreText vertical metrics for a font size and design so layout
/// slots hug visible ink rather than carrying invisible descender space.
public struct HorizonGlyphMetrics: Equatable, Sendable {
    public let capHeight: CGFloat
    public let ascender: CGFloat
    public let descender: CGFloat
    public let leading: CGFloat
    public let lineHeight: CGFloat
    /// Unused line-box space above the capital letters.
    public let topDeadSpace: CGFloat
    /// Unused line-box space below the baseline (numerals carry no descenders).
    public let bottomDeadSpace: CGFloat
    /// Vertical shift that centers the cap-height ink inside a tight hero box.
    public let opticalCenterOffsetY: CGFloat
}

/// Real font-metric helpers, concentric corner math, and Dynamic Type slot
/// sizing shared across Today, Lockout, Sunrise, and the customization studio.
public enum HorizonOpticalMetrics {
    /// Measures real CoreText metrics for `fontSize` in `style`'s system font
    /// design (`Rounded`, `Standard`, or `Serif`).
    public static func glyphMetrics(
        fontSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> HorizonGlyphMetrics {
        let font = systemFont(size: max(1, fontSize), style: style)
        let capHeight = CTFontGetCapHeight(font)
        let ascender = CTFontGetAscent(font)
        let descender = CTFontGetDescent(font)
        let leading = CTFontGetLeading(font)
        let lineHeight = ascender + descender + leading
        let topDeadSpace = max(0, ascender - capHeight)
        let bottomDeadSpace = max(0, descender + leading)
        // A line box centered at `lineHeight / 2` places the cap-height center
        // above the box center by `(bottomDeadSpace - topDeadSpace) / 2`.
        let opticalCenterOffsetY = (bottomDeadSpace - topDeadSpace) * 0.5
        return HorizonGlyphMetrics(
            capHeight: capHeight,
            ascender: ascender,
            descender: descender,
            leading: leading,
            lineHeight: lineHeight,
            topDeadSpace: topDeadSpace,
            bottomDeadSpace: bottomDeadSpace,
            opticalCenterOffsetY: opticalCenterOffsetY
        )
    }

    /// Tight hero slot height sized around the rendered numeral cap height.
    public static func opticalHeroHeight(
        fontSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let metrics = glyphMetrics(fontSize: fontSize, style: style)
        return ceil(metrics.capHeight + 4)
    }

    /// Optical tagline height sized from real cap height and descender.
    public static func opticalTaglineHeight(
        fontSize: CGFloat,
        extraLines: CGFloat = 0,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let metrics = glyphMetrics(fontSize: fontSize, style: style)
        return ceil(metrics.capHeight + metrics.descender + extraLines)
    }

    /// Tight ink-to-ink gap between a display clock and its immediate tagline.
    public static func opticalDisplayGap(clockSize: CGFloat) -> CGFloat {
        let cap = glyphMetrics(fontSize: clockSize).capHeight
        return min(28, max(14, (cap * 0.22).rounded()))
    }

    /// Unused vertical space beneath the lowest inked numeral path in `sample`.
    /// Curved digits (`9`, `0`, `3`, `6`, `8`) overshoot below the baseline, so
    /// trimming the full font descent slices into visible bottom curves.
    public static func clockBottomDeadSpace(
        sample: String,
        fontSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let font = systemFont(size: max(1, fontSize), style: style)
        let descent = CTFontGetDescent(font)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: sample, attributes: attributes)
        )
        let glyphBounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return max(0, ((descent + glyphBounds.minY) * 0.70).rounded(.down))
    }

    /// Proportional subtitle size for the Lockout headline under `clockSize`.
    public static func lockoutHeadlineSize(forClockSize clockSize: CGFloat) -> CGFloat {
        min(48, max(26, (clockSize * 0.27).rounded()))
    }

    /// Proportional status-line size for Today's countdown under `numeralSize`.
    public static func todayLineSize(forNumeralSize numeralSize: CGFloat) -> CGFloat {
        min(26, max(17, (numeralSize * 0.175).rounded()))
    }

    /// Proportional size for Today's One Thing token under `numeralSize`.
    public static func todayOneThingSize(forNumeralSize numeralSize: CGFloat) -> CGFloat {
        min(24, max(18, (numeralSize * 0.16).rounded()))
    }

    /// Stack spacing that produces clean visible ink-to-ink breathing room
    /// between a trimmed display clock and an untrimmed subtitle below it.
    public static func displayToSubtitleGap(
        clockSize: CGFloat,
        subtitleSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let clockCap = glyphMetrics(fontSize: clockSize, style: style).capHeight
        let subtitleTop = glyphMetrics(fontSize: subtitleSize, style: .rounded).topDeadSpace
        let targetInkGap = min(44, max(24, (clockCap * 0.34).rounded()))
        return max(18, (targetInkGap - subtitleTop * 0.5).rounded())
    }

    /// Measured width of a rendered clock (tabular numerals, optional AM/PM
    /// period, inter-part gap, and a rounding cushion) so a hero slot never
    /// truncates two-digit hours such as `10:04 PM` into `10:... PM`.
    public static func clockWidth(
        numerals: String,
        period: String?,
        fontSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        let size = max(1, fontSize)
        let numeralFont = systemFont(size: size, style: style, monospacedDigits: true)
        var measured = lineWidth(numerals, font: numeralFont)
        if let period, !period.isEmpty {
            let periodFont = systemFont(size: size * 0.28, style: style)
            measured += max(4, size * 0.055) + lineWidth(period, font: periodFont)
        }
        return ceil(measured) + 8
    }

    /// Computes a clock font size that fits `maxWidth` at `1.0x` scale using
    /// real CoreText tabular typographic widths, preventing truncation or
    /// `.minimumScaleFactor` shrinking inside a tighter layout box.
    public static func fittedClockFontSize(
        numerals: String,
        period: String?,
        maxWidth: CGFloat,
        preferredSize: CGFloat,
        style: RestAppearancePreferences.ClockStyle = .rounded
    ) -> CGFloat {
        guard maxWidth > 0, preferredSize > 0 else { return max(24, preferredSize) }
        let measured = clockWidth(
            numerals: numerals, period: period, fontSize: preferredSize, style: style
        )
        guard measured > maxWidth, measured > 0 else { return preferredSize }
        var fitted = max(24, (preferredSize * (maxWidth / measured)).rounded(.down))
        while fitted > 24,
              clockWidth(
                  numerals: numerals, period: period, fontSize: fitted, style: style
              ) > maxWidth {
            fitted -= 1
        }
        return fitted
    }

    private static func lineWidth(_ string: String, font: CTFont) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: string, attributes: attributes)
        )
        return ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }

    /// Concentric inner corner radius for a rounded container with `inset`.
    public static func concentricRadius(outer: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outer - inset)
    }

    /// Scaled 2-line height for Today's One Thing token including vertical
    /// padding so text never overflows or leaks outside `HorizonHush`.
    public static func oneThingSlotHeight(
        fontSize: CGFloat,
        dynamicTypeScale: CGFloat
    ) -> CGFloat {
        let scale = max(1.0, dynamicTypeScale)
        let lineHeight = fontSize * scale * 1.25
        return ceil(lineHeight * 2 + 28)
    }

    private static func systemFont(
        size: CGFloat,
        style: RestAppearancePreferences.ClockStyle,
        monospacedDigits: Bool = false
    ) -> CTFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        let design: NSFontDescriptor.SystemDesign = switch style {
        case .rounded: .rounded
        case .serif: .serif
        case .standard: .default
        }
        var descriptor = base.fontDescriptor.withDesign(design) ?? base.fontDescriptor
        if monospacedDigits {
            let feature: [NSFontDescriptor.FeatureKey: Int] = [
                .typeIdentifier: kNumberSpacingType,
                .selectorIdentifier: kMonospacedNumbersSelector
            ]
            descriptor = descriptor.addingAttributes([.featureSettings: [feature]])
        }
        return (NSFont(descriptor: descriptor, size: size) ?? base) as CTFont
    }
}
