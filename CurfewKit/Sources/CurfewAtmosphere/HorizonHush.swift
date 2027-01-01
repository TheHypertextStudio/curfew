import Foundation

/// Quiets the sky behind text that sits over it, inside the field itself, so
/// the result is still the sky's own hard-edged steps with no shape laid on top.
///
/// Two moves, applied to the brightness before it is cut into bands:
///
/// - **Glow.** The horizon's glow is taken out under the text, in a soft dome
///   that rests on the horizon and fades out to the sides and above the text.
///   The sun's own falloff is left alone, so its rings stay round.
/// - **Tone.** When the sun itself is close to the text, every level of the
///   sky is lowered together: brightness below `knee` is scaled by `scale`,
///   and the levels above it are stretched back up to full. Because the remap
///   is monotonic, every band keeps the shape it had; there are only fewer
///   bands below the knee and more, finer ones near the sun.
///
/// ``none`` changes nothing. `HorizonSky.metal` applies the same arithmetic;
/// keep the two in step.
public struct HorizonHush: Equatable, Sendable {
    /// The centre of the text block, in the scene's unit frame (y up).
    public var centre: HorizonPoint
    /// Half-widths of the dome's falloff, in units of the scene's height.
    public var radiusX: Double
    public var radiusY: Double
    /// The share of the horizon's glow removed at the centre, 0 to 1.
    public var glow: Double
    /// How much the levels below ``knee`` are scaled, 0 to 1. 1 leaves them.
    public var scale: Double
    /// The brightness up to which ``scale`` applies.
    public var knee: Double
    /// How strongly the sun and moon discs are suppressed inside the text
    /// block core, 0 to 1. 0 leaves both discs untouched.
    public var discMask: Double

    public init(
        centre: HorizonPoint, radiusX: Double, radiusY: Double, glow: Double, scale: Double,
        knee: Double, discMask: Double = 0
    ) {
        self.centre = centre
        self.radiusX = radiusX
        self.radiusY = radiusY
        self.glow = glow
        self.scale = scale
        self.knee = knee
        self.discMask = discMask
    }

    /// Leaves the sky exactly as the model draws it.
    public static let none = HorizonHush(
        centre: HorizonPoint(x: 0.5, y: 0.5), radiusX: 1, radiusY: 1, glow: 0, scale: 1, knee: 1,
        discMask: 0
    )

    /// True when the hush changes nothing.
    public var isNone: Bool {
        glow <= 0 && scale >= 1 && discMask <= 0
    }

    /// How strongly the glow is removed at a point: 1 from the centre down to
    /// the horizon, falling off as a Gaussian to the sides and above.
    public func weight(at point: HorizonPoint, aspect: Double) -> Double {
        guard glow > 0, radiusX > 0, radiusY > 0 else { return 0 }
        let across = (point.x - centre.x) * aspect / radiusX
        let above = max(point.y - centre.y, 0) / radiusY
        return exp(-(across * across + above * above))
    }

    /// How strongly the tone remap applies at a point: 1 everywhere inside an
    /// ellipse enclosing the text block corners (keeping contrast checks exact)
    /// and fading organically outside with no rectangular contour.
    public func toneWeight(at point: HorizonPoint, aspect: Double) -> Double {
        guard scale < 1, radiusX > 0, radiusY > 0 else { return 0 }
        let coreX = radiusX / HorizonLegibility.reach.across
        let coreY = radiusY / HorizonLegibility.reach.above
        let ellX = max(coreX * 1.42, 0.10)
        let ellY = max(coreY * 1.42, 0.10)
        let radial = hypot((point.x - centre.x) * aspect / ellX, (point.y - centre.y) / ellY)
        let excess = max(radial - 1.0, 0)
        return exp(-excess * excess * 2.2)
    }

    /// Visibility multiplier for the sun and moon discs at `point` (1 outside
    /// the text block core, tapering smoothly to `1 - discMask` inside it so
    /// text keeps full contrast over a disc without taking a wide bite out of
    /// nearby discs).
    public func discVisibility(at point: HorizonPoint, aspect: Double) -> Double {
        guard discMask > 0, radiusX > 0, radiusY > 0 else { return 1 }
        let coreX = radiusX / HorizonLegibility.reach.across
        let coreY = radiusY / HorizonLegibility.reach.above
        let deltaX = max(abs(point.x - centre.x) * aspect - coreX, 0)
        let deltaY = max(abs(point.y - centre.y) - coreY, 0)
        let outside = hypot(deltaX, deltaY)
        return mix(1 - discMask, 1, smoothstep(0.0, 0.03, outside))
    }

    /// The tone remap applied to a brightness level.
    public func toned(_ level: Double) -> Double {
        guard scale < 1 else { return level }
        if level <= knee {
            return level * scale
        }
        let lowered = knee * scale
        return lowered + (level - knee) * (1 - lowered) / max(1 - knee, 1e-4)
    }

    /// The values the shader reads: the dome's shape (centre x, centre y,
    /// radius x, radius y) and its tone (glow, scale, knee, discMask).
    public var shaderShape: [Float] {
        [Float(centre.x), Float(centre.y), Float(radiusX), Float(radiusY)]
    }

    public var shaderTone: [Float] {
        [Float(glow), Float(scale), Float(knee), Float(discMask)]
    }

    /// Linearly interpolates every field between two hushes so transitions
    /// between Lockout, Sunrise, and Ambient fade smoothly instead of popping
    /// the sky dome off in a single frame.
    public static func lerp(from start: HorizonHush, to end: HorizonHush, amount: Double)
        -> HorizonHush {
        let clamped = min(max(amount, 0), 1)
        if clamped <= 0 {
            return start
        }
        if clamped >= 1 {
            return end
        }
        return HorizonHush(
            centre: HorizonPoint(
                x: mix(start.centre.x, end.centre.x, clamped),
                y: mix(start.centre.y, end.centre.y, clamped)
            ),
            radiusX: mix(start.radiusX, end.radiusX, clamped),
            radiusY: mix(start.radiusY, end.radiusY, clamped),
            glow: mix(start.glow, end.glow, clamped),
            scale: mix(start.scale, end.scale, clamped),
            knee: mix(start.knee, end.knee, clamped),
            discMask: mix(start.discMask, end.discMask, clamped)
        )
    }
}
