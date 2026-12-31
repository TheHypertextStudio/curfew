import CurfewAtmosphere
import SwiftUI

/// Where Today's text sits over the sky, in the scene's unit frame: the
/// numerals (or a statement), the line under them, the one thing where it
/// sits in the sky, and the actions.
struct TodayTextRegions: Equatable {
    var numerals: HorizonUnitRegion
    var line: HorizonUnitRegion
    var oneThing: HorizonUnitRegion?
    var actions: HorizonUnitRegion?

    /// Each region with the contrast its text needs.
    var needs: [(region: HorizonUnitRegion, ratio: Double)] {
        [
            (numerals, TodaySkyLegibility.largeTextRatio),
            (line, TodaySkyLegibility.textRatio),
            oneThing.map { ($0, TodaySkyLegibility.textRatio) },
            actions.map { ($0, TodaySkyLegibility.textRatio) }
        ].compactMap(\.self)
    }

    /// The smallest rectangle holding all of them.
    var block: HorizonUnitRegion {
        let all = [numerals, line] + [oneThing, actions].compactMap(\.self)
        return HorizonUnitRegion(
            minX: all.map(\.minX).min() ?? 0, maxX: all.map(\.maxX).max() ?? 1,
            minY: all.map(\.minY).min() ?? 0, maxY: all.map(\.maxY).max() ?? 1
        )
    }
}

extension TodayMetrics {
    /// The areas the sky block occupies on a sky of `size`, from the same
    /// arithmetic as the layout, each widened so a longer string or a rolled
    /// digit stays inside.
    func textRegions(in size: CGSize) -> TodayTextRegions {
        let height = Double(size.height)
        let width = Double(size.width)
        let horizon = height * (1 - HorizonGeometry.horizon)
        let actionsHeight = stacksActions ? 96.0 : 44.0
        let actionsBottom = horizon - Double(actionsToHorizon)
        let actionsTop = actionsBottom - actionsHeight
        let lineBottom = actionsTop - Double(lineToActions)
        let lineTop = lineBottom - Double(line) * 1.5
        let numeralsBottom = lineTop - Double(headlineToLine)
        let numeralsTop = numeralsBottom - Double(numeral) * 1.25
        func unitY(_ top: Double) -> Double {
            1 - top / height
        }
        func across(_ points: Double) -> (Double, Double) {
            let half = points / 2 / width
            return (max(0, 0.5 - half), min(1, 0.5 + half))
        }
        func region(width points: Double, top: Double, bottom: Double) -> HorizonUnitRegion {
            let span = across(points)
            return HorizonUnitRegion(
                minX: span.0, maxX: span.1, minY: unitY(bottom), maxY: unitY(top)
            )
        }
        let oneThingBottom = horizon - Double(horizonToGround)
        let oneThingTop = oneThingBottom - Double(oneThing) * 2.8
        return TodayTextRegions(
            numerals: region(
                width: Double(numeral) * 2.8,
                top: numeralsTop,
                bottom: numeralsBottom
            ),
            line: region(width: min(width - 32, 420), top: lineTop, bottom: lineBottom),
            oneThing: region(
                width: min(width - 32, Double(groundWidth)),
                top: oneThingTop,
                bottom: oneThingBottom
            ),
            actions: region(width: min(width - 32, 360), top: actionsTop, bottom: actionsBottom)
        )
    }
}

/// Keeps warm white text readable on every sky without drawing anything over it.
///
/// Nothing is laid on the sky. The sky itself is quieted behind the text
/// (``HorizonHush``): first the horizon's glow is taken out under the text
/// block, and only if that is not enough (the sun close to the countdown)
/// are all of the sky's levels lowered together, which keeps every band's
/// shape and the sun's rings round. Both act before the field is cut into
/// bands, so the result is still the sky's own hard-edged steps with no edge
/// or patch of another colour.
///
/// The measure is phase independent: a band's ramp position never exceeds
/// the brightness under it by more than the widest anti-aliased edge
/// (``margin``), so holding the brightness under each piece of text at or
/// below the brightest ramp position that still gives its contrast holds it
/// for every band phase. `TodaySkyLegibilityTests` checks the colours
/// actually drawn.
enum TodaySkyLegibility {
    /// Warm white, the ink over the sky.
    static let ink = HorizonLegibility.ink
    /// Large numerals and headlines.
    static let largeTextRatio = HorizonLegibility.largeTextRatio
    /// Every other line, and button labels.
    static let textRatio = HorizonLegibility.textRatio
    /// The furthest an anti-aliased band edge can lift the ramp position
    /// above the brightness under it: the shader's widest edge, in bands.
    static let margin = HorizonLegibility.margin
    /// How far the glow's dome reaches past the text block, as multiples of
    /// the block's half-width and half-height.
    static let reach = HorizonLegibility.reach

    /// The hush for Today's text on a sky of `size` at this moment.
    static func hush(
        for frame: HorizonFrame, size: CGSize, regions: TodayTextRegions,
        palette: HorizonPalette = .standard
    ) -> HorizonHush {
        HorizonLegibility.hush(
            for: frame,
            size: size,
            block: regions.block,
            needs: regions.needs.map { HorizonLegibility.Need(region: $0.region, ratio: $0.ratio) },
            palette: palette
        )
    }

    /// The brightest ramp position whose colour still gives warm white
    /// `ratio` against it, at this moment's elevation.
    static func brightestPosition(
        for frame: HorizonFrame, ratio: Double, palette: HorizonPalette = .standard
    ) -> Double {
        HorizonLegibility.brightestPosition(for: frame, ratio: ratio, palette: palette)
    }

    /// A 25 by 13 grid of points over `region`.
    static func grid(in region: HorizonUnitRegion) -> [HorizonPoint] {
        HorizonLegibility.grid(in: region)
    }

    /// Relative luminance of an sRGB colour.
    static func luminance(_ color: HorizonRGB) -> Double {
        HorizonLegibility.luminance(color)
    }

    /// WCAG contrast ratio between two sRGB colours.
    static func contrast(_ first: HorizonRGB, _ second: HorizonRGB) -> Double {
        HorizonLegibility.contrast(first, second)
    }
}

extension HorizonSkyView {
    /// The sky behind Today's text, quieted so `metrics`' text reads at
    /// every moment, in `palette`.
    init(
        today frame: HorizonFrame, isDayRunning: Bool, palette: HorizonPalette,
        metrics: @escaping (CGSize) -> TodayMetrics
    ) {
        self.init(
            today: frame, isDayRunning: isDayRunning, palette: palette,
            regions: { metrics($0).textRegions(in: $0) }
        )
    }

    /// The sky behind text laid out in `regions`, quieted the same way.
    init(
        today frame: HorizonFrame, isDayRunning: Bool, palette: HorizonPalette,
        regions: @escaping (CGSize) -> TodayTextRegions
    ) {
        self.init(frame: frame, isDayRunning: isDayRunning) { size in
            TodaySkyLegibility.hush(
                for: frame, size: size, regions: regions(size), palette: palette
            )
        }
    }
}
