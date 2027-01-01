import Foundation

/// The CPU evaluation of the Horizon field. It is a line-for-line port of the
/// prototype's fragment shader (`scene()`), and `Curfew/UI/Horizon/HorizonSky.metal`
/// is the same code for the GPU. Keep the three in step.
public enum HorizonField {
    /// Brightness at a point: the screen blend of a falloff around the sun, a
    /// falloff around the moon, and a falloff above the horizon that
    /// strengthens while the sun is low. `hush` quiets it behind text
    /// (``HorizonHush``); the default leaves it as the model draws it.
    public static func brightness(
        at point: HorizonPoint, aspect: Double, frame: HorizonFrame, hush: HorizonHush = .none
    ) -> Double {
        let horizon = HorizonGeometry.horizon
        let above = max((point.y - horizon) / (1 - horizon), 0)
        let toSun = hypot((point.x - frame.sun.x) * aspect, point.y - frame.sun.y)
        let toMoon = hypot((point.x - frame.moon.x) * aspect, point.y - frame.moon.y)
        let low = 1 - smoothstep(0.05, 0.6, abs(frame.elevation))
        let sun = 1 - exp(-toSun * 2.4) * frame.sunWeight
        let moon = 1 - exp(-toMoon * 3.2) * frame.moonWeight * 0.7
        let quiet = 1 - hush.glow * hush.weight(at: point, aspect: aspect)
        let sky = 1 - exp(-above * 3.2) * mix(0.34, 0.9, low) * quiet
        let raw = 1 - sun * moon * sky
        let toneFactor = hush.toneWeight(at: point, aspect: aspect)
        return mix(raw, hush.toned(raw), toneFactor)
    }

    /// The step a brightness falls in, as a ramp position. `edgeWidth` is the
    /// anti-aliasing width in band units (the shader's clamped `fwidth`).
    public static func quantised(_ level: Double, bandPhase: Double, edgeWidth: Double) -> Double {
        let count = Double(HorizonGeometry.bandCount)
        let band = level * count + bandPhase
        let fraction = band - floor(band)
        let stepped = floor(band) + smoothstep(1 - edgeWidth, 1, fraction)
        return (stepped - bandPhase) / count
    }

    /// The shader's edge width from the screen-space rate of change of the
    /// band coordinate (`fwidth(level * 14)`).
    public static func edgeWidth(levelChangePerPixel: Double) -> Double {
        min(max(levelChangePerPixel * Double(HorizonGeometry.bandCount) * 1.1, 0), 0.45)
    }

    /// The surface being drawn: its width over height, and its height in
    /// device pixels (anti-aliasing is 1.5 pixels wide, as in the shader).
    public struct Canvas: Equatable, Sendable {
        public var aspect: Double
        public var pixelHeight: Double

        public init(aspect: Double, pixelHeight: Double) {
            self.aspect = aspect
            self.pixelHeight = pixelHeight
        }
    }

    /// Where the band edges fall: the drift phase and the anti-aliasing width
    /// in band units.
    public struct Bands: Equatable, Sendable {
        public var phase: Double
        public var edgeWidth: Double

        public init(phase: Double, edgeWidth: Double) {
            self.phase = phase
            self.edgeWidth = edgeWidth
        }
    }

    /// How much of the moon's lit face shows at a point given in moon radii
    /// from its centre, 0 to 1. The line between the faces is half an ellipse
    /// as tall as the disc. It is `softness` wide to each side, and it moves
    /// that far out of the way as the moon fills or empties, so a full moon is
    /// lit up to its edge all the way round and a new one has no bright rim.
    static func moonLight(
        across: Double, upward: Double, phase: Double, softness: Double
    ) -> Double {
        let width = cos(phase)
        let half = sqrt(max(1 - upward * upward, 0))
        let slope = max(sqrt(half * half + width * width * upward * upward), 1e-4)
        let side = sin(phase) >= 0 ? across : -across
        let distance = (side - half * width) * half / slope
        return smoothstep(-softness, softness, distance - softness * width)
    }

    /// The final colour at a point, in `palette`.
    public static func color(
        at point: HorizonPoint, canvas: Canvas, frame: HorizonFrame, bands: Bands,
        palette: HorizonPalette = .standard, hush: HorizonHush = .none
    ) -> HorizonRGB {
        palette.fieldColor(
            at: point,
            level: brightness(at: point, aspect: canvas.aspect, frame: frame, hush: hush),
            canvas: canvas, frame: frame, bands: bands, hush: hush
        )
    }
}

extension HorizonPalette {
    /// The final colour at a point whose brightness is already known, in
    /// this palette.
    func fieldColor(
        at point: HorizonPoint, level: Double, canvas: HorizonField.Canvas, frame: HorizonFrame,
        bands: HorizonField.Bands, hush: HorizonHush = .none
    ) -> HorizonRGB {
        if point.y < HorizonGeometry.horizon {
            return ground(elevation: frame.elevation)
        }
        let aspect = canvas.aspect
        let step = HorizonField.quantised(level, bandPhase: bands.phase, edgeWidth: bands.edgeWidth)
        var color = ramp(step, elevation: frame.elevation + (step - 0.5) * 0.24)
        let edge = 1.5 / max(canvas.pixelHeight, 1)
        let visibility = hush.discVisibility(at: point, aspect: aspect)

        // The sun disc, in the brightest stop of a slightly higher sky.
        let toSun = hypot((point.x - frame.sun.x) * aspect, point.y - frame.sun.y)
        let radius = HorizonGeometry.sunRadius
        let disc = (1 - smoothstep(radius - edge, radius + edge, toSun))
            * (frame.sunWeight >= 0.01 ? 1 : 0) * visibility
        let sunColor = ramp(1, elevation: frame.elevation + 0.12)
            .scaled(1.02).offset(0.03)
        color = color.mixed(with: sunColor, disc)

        // The moon, with a terminator from the phase angle.
        let across = (point.x - frame.moon.x) * aspect / HorizonGeometry.moonRadius
        let upward = (point.y - frame.moon.y) / HorizonGeometry.moonRadius
        let squared = across * across + upward * upward
        let face = moonDark.mixed(with: moonLit, HorizonField.moonLight(
            across: across, upward: upward, phase: frame.moonPhase,
            softness: edge / HorizonGeometry.moonRadius
        ))
        let moonDisc = (1 - smoothstep(1 - edge * 40, 1 + edge * 40, squared))
            * smoothstep(0, 0.25, frame.moonWeight) * visibility
        let star = starIntensity(
            at: point, aspect: aspect, frame: frame, bands: bands, hush: hush
        )
        color = color.mixed(with: moonLit, min(max(star, 0), 1))
        return color.mixed(with: face, moonDisc)
    }

    private func starHash(_ cellX: Double, _ cellY: Double, seed: Double) -> Double {
        let dotProduct = cellX * (127.1 + seed) + cellY * (311.7 + seed * 1.7)
        let value = sin(dotProduct) * 43758.5453
        return value - floor(value)
    }

    /// Deterministic night starfield matching `HorizonSky.metal`, masked away
    /// from the horizon, the moon halo, and hushed text cores.
    private func starIntensity(
        at point: HorizonPoint, aspect: Double, frame: HorizonFrame,
        bands: HorizonField.Bands, hush: HorizonHush
    ) -> Double {
        let horizon = HorizonGeometry.horizon
        guard point.y > horizon, frame.elevation < -0.10 else { return 0 }
        let nightFactor = 1 - smoothstep(-0.38, -0.10, frame.elevation)
        let above = max((point.y - horizon) / (1 - horizon), 0)
        let horizonFade = smoothstep(0, 0.18, above)
        let toMoon = hypot((point.x - frame.moon.x) * aspect, point.y - frame.moon.y)
        let moonFade = frame.moonWeight > 0.01 ? smoothstep(0.08, 0.22, toMoon) : 1
        let textMask = 1 - 0.9 * max(
            hush.toneWeight(at: point, aspect: aspect),
            hush.weight(at: point, aspect: aspect)
        )
        let scaledX = point.x * aspect * 42.0
        let scaledY = point.y * 42.0
        let cellX = floor(scaledX)
        let cellY = floor(scaledY)
        let localX = scaledX - cellX
        let localY = scaledY - cellY
        let starSeed = starHash(cellX, cellY, seed: 0)
        guard starSeed > 0.915 else { return 0 }
        let jitterX = starHash(cellX, cellY, seed: 17.3)
        let jitterY = starHash(cellX, cellY, seed: 43.9)
        let brightnessSeed = starHash(cellX, cellY, seed: 89.1)
        let deltaX = localX - (0.2 + 0.6 * jitterX)
        let deltaY = localY - (0.2 + 0.6 * jitterY)
        let core = exp(-(deltaX * deltaX + deltaY * deltaY) * 65.0)
        let twinkle = 0.86 + 0.14 * sin((bands.phase + jitterX) * 6.28318)
        return core * (0.28 + 0.34 * brightnessSeed) * twinkle * nightFactor * horizonFade
            * moonFade * textMask
    }
}
