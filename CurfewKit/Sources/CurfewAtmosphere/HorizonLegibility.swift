import CoreGraphics
import Foundation

/// A rectangle in the Horizon scene's unit frame, y up.
public struct HorizonUnitRegion: Equatable, Sendable {
    public var minX: Double
    public var maxX: Double
    public var minY: Double
    public var maxY: Double

    public init(minX: Double, maxX: Double, minY: Double, maxY: Double) {
        self.minX = minX
        self.maxX = maxX
        self.minY = minY
        self.maxY = maxY
    }
}

/// Keeps warm white text readable on every Horizon sky by quieting the field
/// itself (``HorizonHush``) before banding, with no overlay drawn on top.
///
/// Shared by the app's Today/Menu surfaces and the desktop widget so both use
/// identical WCAG contrast arithmetic and dome geometry.
public enum HorizonLegibility {
    /// A region of text and the minimum WCAG contrast ratio it requires.
    public struct Need: Equatable, Sendable {
        public var region: HorizonUnitRegion
        public var ratio: Double

        public init(region: HorizonUnitRegion, ratio: Double) {
            self.region = region
            self.ratio = ratio
        }
    }

    /// Warm white, the ink over the sky.
    public static let ink = HorizonRGB(0.99, 0.97, 0.94)
    /// Large numerals and headlines.
    public static let largeTextRatio = 3.0
    /// Every other line, and button labels.
    public static let textRatio = 4.5
    /// The furthest an anti-aliased band edge can lift the ramp position
    /// above the brightness under it: the shader's widest edge, in bands.
    public static let margin = 0.45 / Double(HorizonGeometry.bandCount)
    /// How far the glow's dome reaches past the text block, as multiples of
    /// the block's half-width and half-height.
    public static let reach = (across: 2.1, above: 2.25)

    /// The hush for `needs` inside `block` on a sky of `size` at this moment.
    public static func hush(
        for frame: HorizonFrame,
        size: CGSize,
        block: HorizonUnitRegion,
        needs: [Need],
        palette: HorizonPalette = .standard
    ) -> HorizonHush {
        guard size.width > 0, size.height > 0 else { return .none }
        let aspect = Double(size.width / size.height)
        let shape = dome(for: block, aspect: aspect)
        let limits = buildLimits(for: frame, needs: needs, palette: palette)
        func measure(glow: Double) -> Measure {
            var trial = shape
            trial.glow = glow
            return Measure(limits: limits, frame: frame, aspect: aspect, hush: trial)
        }
        let needsDiscMask = discOverlapsAnyNeed(
            frame: frame, size: size, aspect: aspect, needs: needs
        )
        if measure(glow: 0).scale >= 1 {
            guard needsDiscMask else { return .none }
            var masked = shape
            masked.discMask = 1
            return masked
        }
        var result = shape
        result.discMask = needsDiscMask ? 1 : 0
        result.glow = solveGlow(measure: measure)
        let measured = measure(glow: result.glow)
        if measured.scale < 1 {
            result.scale = measured.scale
            result.knee = measured.brightest
        }
        return result
    }

    private static func buildLimits(
        for frame: HorizonFrame, needs: [Need], palette: HorizonPalette
    ) -> [Limit] {
        needs.map { need in
            var points = grid(in: need.region)
            if frame.sunWeight >= 0.01 {
                points.append(HorizonPoint(
                    x: min(max(frame.sun.x, need.region.minX), need.region.maxX),
                    y: min(max(frame.sun.y, need.region.minY), need.region.maxY)
                ))
            }
            if frame.moonWeight >= 0.01 {
                points.append(HorizonPoint(
                    x: min(max(frame.moon.x, need.region.minX), need.region.maxX),
                    y: min(max(frame.moon.y, need.region.minY), need.region.maxY)
                ))
            }
            return Limit(
                points: points,
                level: brightestPosition(for: frame, ratio: need.ratio, palette: palette) - margin
            )
        }
    }

    private static func solveGlow(measure: (Double) -> Measure) -> Double {
        if measure(1).scale < 1 {
            return 1
        }
        var low = 0.0
        var high = 1.0
        for _ in 0 ..< 14 {
            let middle = (low + high) / 2
            if measure(middle).scale >= 1 {
                high = middle
            } else {
                low = middle
            }
        }
        return high
    }

    private static func discOverlapsAnyNeed(
        frame: HorizonFrame, size: CGSize, aspect: Double, needs: [Need]
    ) -> Bool {
        let margin = max(0.004, 2.0 / max(Double(size.height), 1))
        func overlaps(center: HorizonPoint, radius: Double) -> Bool {
            let limit = radius + margin
            for need in needs {
                let deltaX = max(need.region.minX - center.x, 0, center.x - need.region.maxX)
                    * aspect
                let deltaY = max(need.region.minY - center.y, 0, center.y - need.region.maxY)
                if hypot(deltaX, deltaY) <= limit {
                    return true
                }
            }
            return false
        }
        if frame.sunWeight >= 0.01, overlaps(center: frame.sun, radius: HorizonGeometry.sunRadius) {
            return true
        }
        if frame.moonWeight >= 0.01,
           overlaps(center: frame.moon, radius: HorizonGeometry.moonRadius) {
            return true
        }
        return false
    }

    /// The brightest ramp position whose colour still gives warm white
    /// `ratio` against it, at this moment's elevation.
    public static func brightestPosition(
        for frame: HorizonFrame, ratio: Double, palette: HorizonPalette = .standard
    ) -> Double {
        func passes(_ position: Double) -> Bool {
            let color = palette.ramp(position, elevation: frame.elevation + (position - 0.5) * 0.24)
            return contrast(ink, color) >= ratio
        }
        guard passes(0) else { return 0 }
        var low = 0.0
        var high = 1.0
        if passes(high) {
            return high
        }
        for _ in 0 ..< 20 {
            let middle = (low + high) / 2
            if passes(middle) {
                low = middle
            } else {
                high = middle
            }
        }
        return low
    }

    /// A 25 by 13 grid of points over `region`.
    public static func grid(in region: HorizonUnitRegion) -> [HorizonPoint] {
        var points: [HorizonPoint] = []
        points.reserveCapacity(25 * 13)
        for column in 0 ... 24 {
            for row in 0 ... 12 {
                points.append(HorizonPoint(
                    x: region.minX + (region.maxX - region.minX) * Double(column) / 24,
                    y: region.minY + (region.maxY - region.minY) * Double(row) / 12
                ))
            }
        }
        return points
    }

    /// Relative luminance of an sRGB colour.
    public static func luminance(_ color: HorizonRGB) -> Double {
        func channel(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.red) + 0.7152 * channel(color.green)
            + 0.0722 * channel(color.blue)
    }

    /// WCAG contrast ratio between two sRGB colours.
    public static func contrast(_ first: HorizonRGB, _ second: HorizonRGB) -> Double {
        let one = luminance(first)
        let two = luminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    private static func dome(for block: HorizonUnitRegion, aspect: Double) -> HorizonHush {
        HorizonHush(
            centre: HorizonPoint(
                x: (block.minX + block.maxX) / 2,
                y: (block.minY + block.maxY) / 2
            ),
            radiusX: (block.maxX - block.minX) / 2 * aspect * reach.across,
            radiusY: (block.maxY - block.minY) / 2 * reach.above,
            glow: 0, scale: 1, knee: 1
        )
    }

    private struct Limit {
        var points: [HorizonPoint]
        var level: Double
    }

    private struct Measure {
        var brightest = 0.0
        var scale = 1.0

        init(limits: [Limit], frame: HorizonFrame, aspect: Double, hush: HorizonHush) {
            for limit in limits {
                for point in limit.points {
                    let level = HorizonField.brightness(
                        at: point, aspect: aspect, frame: frame, hush: hush
                    )
                    self.brightest = max(brightest, level)
                    if level > limit.level {
                        self.scale = min(scale, max(limit.level, 0) / level)
                    }
                }
            }
        }
    }
}
