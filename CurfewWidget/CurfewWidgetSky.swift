import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// Visual sky state derived from the widget phase and remaining daylight.
/// Kept free of WidgetKit so unit tests can verify moods and contrast ratios.
struct CurfewWidgetSkyMood: Equatable, Sendable {
    let elevation: Double
    /// Vertical position of the sun or moon inside the sky region (0 top, 1 horizon).
    let bodyYFraction: Double
    let isNight: Bool
    let showsStars: Bool
    let isDayOff: Bool
    let isReleased: Bool
    let isPaused: Bool

    init(phase: CurfewWidgetPresentation.Phase, sunHeight: Double?, isPaused: Bool) {
        self.isPaused = isPaused
        switch phase {
        case .working:
            let height = min(1, max(0, sunHeight ?? 0.5))
            self.elevation = 0.04 + 0.58 * pow(height, 0.72)
            self.bodyYFraction = 0.86 - 0.58 * height
            self.isNight = false
            self.showsStars = false
            self.isDayOff = false
            self.isReleased = false
        case .warning:
            let height = min(1, max(0, (sunHeight ?? 0) * 6))
            self.elevation = -0.04 + 0.09 * height
            self.bodyYFraction = 0.96 - 0.12 * height
            self.isNight = false
            self.showsStars = false
            self.isDayOff = false
            self.isReleased = false
        case .locked:
            self.elevation = -0.75
            self.bodyYFraction = 0.36
            self.isNight = true
            self.showsStars = true
            self.isDayOff = false
            self.isReleased = false
        case .released:
            self.elevation = 0.06
            self.bodyYFraction = 0.72
            self.isNight = false
            self.showsStars = false
            self.isDayOff = false
            self.isReleased = true
        case .dayOff:
            self.elevation = 0.72
            self.bodyYFraction = 0.28
            self.isNight = false
            self.showsStars = false
            self.isDayOff = true
            self.isReleased = false
        }
    }
}

/// Pure-SwiftUI stepped-band Horizon sky for desktop widgets. Uses layered
/// vector shapes instead of `Canvas` or raster bitmaps so WidgetKit archives
/// every timeline entry quickly and keeps edges sharp at any scale.
struct CurfewWidgetSky: View {
    static let groundRatio: CGFloat = 0.28
    private static let bandStops: [(stop: Double, scale: CGFloat)] = [
        (0.16, 2.05),
        (0.34, 1.60),
        (0.54, 1.22),
        (0.74, 0.88),
        (0.92, 0.56)
    ]

    let mood: CurfewWidgetSkyMood
    let palette: RestAppearancePreferences.Palette
    let isMedium: Bool
    var isFullColor = true

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let groundHeight = height * Self.groundRatio
            let skyHeight = height - groundHeight
            let center = CGPoint(
                x: width * (isMedium ? 0.80 : 0.79),
                y: skyHeight * mood.bodyYFraction
            )

            VStack(spacing: 0) {
                if isFullColor {
                    fullColorSky(width: width, skyHeight: skyHeight, bodyCenter: center)
                    fullColorGround(width: width, groundHeight: groundHeight)
                } else {
                    tintedSky(width: width, skyHeight: skyHeight, bodyCenter: center)
                    tintedGround(width: width, groundHeight: groundHeight)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func fullColorSky(
        width: CGFloat,
        skyHeight: CGFloat,
        bodyCenter: CGPoint
    ) -> some View {
        let horizonPalette = HorizonPalette(palette)
        let farSky = Color(horizonRGB: horizonPalette.ramp(0.0, elevation: mood.elevation))
        let baseRadius = min(width, skyHeight) * (isMedium ? 0.62 : 0.48)
        let bodySize: CGFloat = isMedium ? 40 : 30
        let washOpacity = mood.elevation > 0.2 ? 0.82 : 0.64
        let washMidOpacity = mood.elevation > 0.2 ? 0.50 : 0.30

        return ZStack(alignment: .topLeading) {
            farSky

            ForEach(Array(Self.bandStops.enumerated()), id: \.offset) { _, band in
                let diameter = baseRadius * band.scale * 2
                Circle()
                    .fill(Color(horizonRGB: horizonPalette.ramp(
                        band.stop,
                        elevation: mood.elevation
                    )))
                    .frame(width: diameter, height: diameter)
                    .position(bodyCenter)
            }

            if mood.elevation < 0.22 {
                Rectangle()
                    .fill(
                        Color(horizonRGB: horizonPalette.ramp(0.68, elevation: mood.elevation))
                            .opacity(mood.isNight ? 0.14 : (mood.isReleased ? 0.26 : 0.20))
                    )
                    .frame(width: width, height: skyHeight * 0.18)
                    .position(x: width / 2, y: skyHeight - skyHeight * 0.09)
            }

            if mood.showsStars {
                starsLayer(width: width, skyHeight: skyHeight)
            }

            celestialBody(
                size: bodySize,
                horizonPalette: horizonPalette,
                fullColor: true
            )
            .position(bodyCenter)

            // Palette-native readability wash so warm-white numerals stay crisp
            // even when bright daytime solar bands expand behind the text.
            LinearGradient(
                colors: [
                    farSky.opacity(washOpacity),
                    farSky.opacity(washMidOpacity),
                    farSky.opacity(0)
                ],
                startPoint: .leading,
                endPoint: UnitPoint(x: isMedium ? 0.62 : 0.74, y: 0.5)
            )
        }
        .frame(width: width, height: skyHeight)
        .clipped()
    }

    private func fullColorGround(width: CGFloat, groundHeight: CGFloat) -> some View {
        let horizonPalette = HorizonPalette(palette)
        return ZStack(alignment: .top) {
            Color(horizonRGB: horizonPalette.ground(elevation: mood.elevation))
            Rectangle()
                .fill(AtmospherePalette.warmWhite.opacity(mood.isNight ? 0.14 : 0.28))
                .frame(height: 1)
        }
        .frame(width: width, height: groundHeight)
    }

    private func tintedSky(
        width: CGFloat,
        skyHeight: CGFloat,
        bodyCenter: CGPoint
    ) -> some View {
        let baseRadius = min(width, skyHeight) * (isMedium ? 0.66 : 0.60)
        let bodySize: CGFloat = isMedium ? 38 : 30
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array([1.85, 1.32, 0.86].enumerated()), id: \.offset) { _, scale in
                let diameter = baseRadius * scale * 2
                Circle()
                    .fill(Color.primary.opacity(0.055))
                    .frame(width: diameter, height: diameter)
                    .position(bodyCenter)
            }
            if mood.showsStars {
                starsLayer(width: width, skyHeight: skyHeight, tint: .primary)
            }
            celestialBody(
                size: bodySize,
                horizonPalette: HorizonPalette(palette),
                fullColor: false
            )
            .widgetAccentable()
            .position(bodyCenter)
        }
        .frame(width: width, height: skyHeight)
        .clipped()
    }

    private func tintedGround(width: CGFloat, groundHeight: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Color.primary.opacity(0.08)
            Rectangle()
                .fill(Color.primary.opacity(0.20))
                .frame(height: 1)
        }
        .frame(width: width, height: groundHeight)
    }

    @ViewBuilder
    private func celestialBody(
        size: CGFloat,
        horizonPalette: HorizonPalette,
        fullColor: Bool
    ) -> some View {
        if mood.isNight {
            CrescentMoonShape()
                .fill(
                    fullColor ? Color(horizonRGB: horizonPalette.moonLit) : Color.primary
                        .opacity(0.76)
                )
                .frame(width: size, height: size)
        } else {
            ZStack {
                if mood.isDayOff {
                    Circle()
                        .stroke(
                            fullColor
                                ? Color(red: 1.0, green: 0.91, blue: 0.62).opacity(0.50)
                                : Color.primary.opacity(0.25),
                            lineWidth: 2
                        )
                        .frame(width: size * 1.38, height: size * 1.38)
                }
                Circle()
                    .fill(fullColor ? sunColor(horizonPalette) : Color.primary.opacity(0.68))
                    .frame(width: size, height: size)
            }
        }
    }

    private func sunColor(_ horizonPalette: HorizonPalette) -> Color {
        if mood.elevation > 0.28 {
            return switch palette {
            case .sundown, .warmAmber: Color(red: 1.0, green: 0.85, blue: 0.44)
            case .coolTwilight: Color(red: 0.98, green: 0.91, blue: 0.72)
            }
        }
        let stop = horizonPalette.ramp(1.0, elevation: mood.elevation)
        return Color(
            red: min(1, stop.red * 0.90 + 0.10),
            green: min(1, stop.green * 0.82 + 0.10),
            blue: min(1, stop.blue * 0.68 + 0.04)
        )
    }

    private struct StarDot {
        let xFraction: CGFloat
        let yFraction: CGFloat
        let diameter: CGFloat
        let opacity: Double
    }

    private func starsLayer(
        width: CGFloat,
        skyHeight: CGFloat,
        tint: Color = AtmospherePalette.warmWhite
    ) -> some View {
        let dots = [
            StarDot(xFraction: 0.16, yFraction: 0.22, diameter: 2.5, opacity: 0.78),
            StarDot(xFraction: 0.34, yFraction: 0.16, diameter: 2.0, opacity: 0.56),
            StarDot(xFraction: 0.51, yFraction: 0.29, diameter: 2.2, opacity: 0.68),
            StarDot(xFraction: 0.90, yFraction: 0.19, diameter: 2.4, opacity: 0.82)
        ]
        return ZStack(alignment: .topLeading) {
            ForEach(Array(dots.enumerated()), id: \.offset) { _, star in
                Circle()
                    .fill(tint.opacity(star.opacity))
                    .frame(width: star.diameter, height: star.diameter)
                    .position(x: width * star.xFraction, y: skyHeight * star.yFraction)
            }
            StarSparkleShape()
                .fill(tint.opacity(0.90))
                .frame(width: isMedium ? 9 : 8, height: isMedium ? 9 : 8)
                .position(x: width * (isMedium ? 0.58 : 0.44), y: skyHeight * 0.18)
        }
    }
}

/// Analytical two-arc crescent moon so the inner cutout stays completely
/// transparent over any stepped sky band with zero blend-mode quirks.
private struct CrescentMoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let outerRadius = min(rect.width, rect.height) * 0.5
        let innerRadius = outerRadius * 0.84
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let offsetX = outerRadius * 0.42
        let offsetY = -outerRadius * 0.22
        let cutCenter = CGPoint(x: center.x + offsetX, y: center.y + offsetY)
        let distance = hypot(offsetX, offsetY)

        let along = (outerRadius * outerRadius - innerRadius * innerRadius + distance * distance)
            / (2 * distance)
        let height = sqrt(max(0, outerRadius * outerRadius - along * along))
        let unitX = offsetX / distance
        let unitY = offsetY / distance
        let midX = along * unitX
        let midY = along * unitY
        let lowerTip = CGPoint(
            x: center.x + midX - height * unitY,
            y: center.y + midY + height * unitX
        )
        let upperTip = CGPoint(
            x: center.x + midX + height * unitY,
            y: center.y + midY - height * unitX
        )

        var path = Path()
        path.addArc(
            center: center,
            radius: outerRadius,
            startAngle: .radians(atan2(lowerTip.y - center.y, lowerTip.x - center.x)),
            endAngle: .radians(atan2(upperTip.y - center.y, upperTip.x - center.x)),
            clockwise: false
        )
        path.addArc(
            center: cutCenter,
            radius: innerRadius,
            startAngle: .radians(atan2(upperTip.y - cutCenter.y, upperTip.x - cutCenter.x)),
            endAngle: .radians(atan2(lowerTip.y - cutCenter.y, lowerTip.x - cutCenter.x)),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

/// Playful four-point diamond star used sparingly in the night sky.
private struct StarSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let midX = rect.midX
        let midY = rect.midY
        let insetX = rect.width * 0.36
        let insetY = rect.height * 0.36
        var path = Path()
        path.move(to: CGPoint(x: midX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: midY),
            control: CGPoint(x: midX + rect.width * 0.14, y: midY - rect.height * 0.14)
        )
        path.addQuadCurve(
            to: CGPoint(x: midX, y: rect.maxY),
            control: CGPoint(x: rect.maxX - insetX, y: midY + rect.height * 0.14)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: midY),
            control: CGPoint(x: midX - rect.width * 0.14, y: rect.maxY - insetY)
        )
        path.addQuadCurve(
            to: CGPoint(x: midX, y: rect.minY),
            control: CGPoint(x: rect.minX + insetX, y: midY - rect.height * 0.14)
        )
        path.closeSubpath()
        return path
    }
}

private extension Color {
    init(horizonRGB rgb: HorizonRGB) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}
