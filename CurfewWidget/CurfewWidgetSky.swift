import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Visual sky mood derived from the widget phase and remaining daylight.
/// Produces an authentic ``HorizonFrame`` for ``HorizonRenderer`` so desktop
/// widgets share the exact sky model as Today and the rest screen.
struct CurfewWidgetSkyMood: Equatable, Sendable {
    let phase: CurfewWidgetPresentation.Phase
    let sunHeight: Double?
    let elevation: Double
    let isNight: Bool
    let isPaused: Bool

    init(phase: CurfewWidgetPresentation.Phase, sunHeight: Double?, isPaused: Bool) {
        self.phase = phase
        self.sunHeight = sunHeight
        self.isPaused = isPaused
        switch phase {
        case .working:
            let height = min(1, max(0, sunHeight ?? 0.5))
            self.elevation = 0.06 + 0.56 * pow(height, 0.72)
            self.isNight = false
        case .warning:
            let height = min(1, max(0, (sunHeight ?? 0) * 6))
            self.elevation = -0.04 + 0.10 * height
            self.isNight = false
        case .locked:
            self.elevation = -0.75
            self.isNight = true
        case .released:
            self.elevation = 0.06
            self.isNight = false
        case .dayOff:
            self.elevation = 0.72
            self.isNight = false
        }
    }

    /// Maps this widget mood to a real ``HorizonFrame`` placed so the sun or
    /// moon breathes in open sky on the right while text anchors bottom-left.
    func horizonFrame(isMedium: Bool, date: Date) -> HorizonFrame {
        let moonPhase = HorizonMoment.moonPhaseAngle(at: date)
        switch phase {
        case .working:
            let height = min(1, max(0, sunHeight ?? 0.5))
            return Self.sunFrame(
                sunX: isMedium ? (0.87 - 0.08 * height) : (0.86 - 0.06 * height),
                sunY: 0.36 + 0.42 * height,
                weight: 1,
                elevation: elevation,
                moonPhase: moonPhase
            )
        case .warning:
            let height = min(1, max(0, (sunHeight ?? 0) * 6))
            return Self.sunFrame(
                sunX: isMedium ? 0.87 : 0.85,
                sunY: HorizonGeometry.horizon + 0.02 + 0.06 * height,
                weight: 1,
                elevation: elevation,
                moonPhase: moonPhase
            )
        case .locked:
            return HorizonFrame(
                sun: HorizonPoint(x: 1.2, y: 0.0),
                sunWeight: 0,
                moon: HorizonPoint(x: isMedium ? 0.86 : 0.83, y: 0.75),
                moonWeight: 1,
                elevation: elevation,
                moonPhase: moonPhase
            )
        case .released:
            return Self.sunFrame(
                sunX: isMedium ? 0.86 : 0.85,
                sunY: 0.36,
                weight: 0.65,
                elevation: elevation,
                moonPhase: moonPhase
            )
        case .dayOff:
            return Self.sunFrame(
                sunX: isMedium ? 0.85 : 0.83,
                sunY: 0.78,
                weight: 1,
                elevation: elevation,
                moonPhase: moonPhase
            )
        }
    }

    private static func sunFrame(
        sunX: Double,
        sunY: Double,
        weight: Double,
        elevation: Double,
        moonPhase: Double
    ) -> HorizonFrame {
        HorizonFrame(
            sun: HorizonPoint(x: sunX, y: sunY),
            sunWeight: weight,
            moon: HorizonPoint(x: 1.2, y: 0.2),
            moonWeight: 0,
            elevation: elevation,
            moonPhase: moonPhase
        )
    }
}

/// Curfew's real 14-step Horizon sky rendered via ``HorizonRenderer`` with
/// ``HorizonLegibility`` quieting the field behind the countdown and status
/// line. Caps render scale at 2x to keep WidgetKit timeline archives bounded.
struct CurfewWidgetSky: View {
    let mood: CurfewWidgetSkyMood
    let palette: RestAppearancePreferences.Palette
    var date = Date()
    let isMedium: Bool
    var isFullColor = true
    @Environment(\.displayScale) private var displayScale

    /// Full Horizon canvas size that aligns the horizon line with the bottom
    /// edge of `visibleSize` so stepped sky fills 100% of the widget surface.
    static func skySize(for visibleSize: CGSize) -> CGSize {
        HorizonGeometry.fullBleedSkySize(for: visibleSize)
    }

    /// Text boxes in the unit Horizon frame (y up) matching ``CurfewWidgetFace``
    /// laid out over the full-bleed sky canvas.
    static func textRegions(
        in size: CGSize,
        isMedium: Bool
    ) -> (block: HorizonUnitRegion, needs: [HorizonLegibility.Need]) {
        let sky = skySize(for: size)
        let width = max(1, Double(sky.width))
        let skyHeight = max(1, Double(sky.height))
        let horizon = HorizonGeometry.horizon
        let inset = isMedium ? 18.0 : 14.0
        let bottomMargin = isMedium ? 16.0 : 14.0
        let lineHeight = isMedium ? 18.0 : 28.0
        let numeralSize = isMedium ? 52.0 : 40.0
        let gap = isMedium ? -4.0 : -2.0
        let trailing = isMedium ? max(inset, width * 0.24) : max(inset, width * 0.16)
        let maxTextWidth = max(1, width - inset - trailing)

        let lineBottom = bottomMargin
        let lineTop = lineBottom + lineHeight
        let numeralsBottom = lineTop + gap
        let numeralsTop = numeralsBottom + numeralSize * 1.12

        let lineMaxX = min(width - trailing, inset + (isMedium ? 235.0 : maxTextWidth))
        let numeralMaxX = min(width - trailing, inset + numeralSize * (isMedium ? 2.9 : 2.7))

        let lineRegion = HorizonUnitRegion(
            minX: inset / width,
            maxX: lineMaxX / width,
            minY: horizon + lineBottom / skyHeight,
            maxY: horizon + lineTop / skyHeight
        )
        let numeralsRegion = HorizonUnitRegion(
            minX: inset / width,
            maxX: numeralMaxX / width,
            minY: horizon + numeralsBottom / skyHeight,
            maxY: horizon + numeralsTop / skyHeight
        )
        let block = HorizonUnitRegion(
            minX: min(lineRegion.minX, numeralsRegion.minX),
            maxX: max(lineRegion.maxX, numeralsRegion.maxX),
            minY: min(lineRegion.minY, numeralsRegion.minY),
            maxY: max(lineRegion.maxY, numeralsRegion.maxY)
        )
        return (
            block: block,
            needs: [
                HorizonLegibility.Need(
                    region: numeralsRegion,
                    ratio: HorizonLegibility.largeTextRatio
                ),
                HorizonLegibility.Need(
                    region: lineRegion,
                    ratio: HorizonLegibility.textRatio
                )
            ]
        )
    }

    /// Computes the quiet dome for `frame` so warm-white text stays legible
    /// across every band phase without placing any gradient over the sky.
    static func hush(
        for frame: HorizonFrame,
        size: CGSize,
        isMedium: Bool,
        palette: HorizonPalette
    ) -> HorizonHush {
        let regions = textRegions(in: size, isMedium: isMedium)
        return HorizonLegibility.hush(
            for: frame,
            size: skySize(for: size),
            block: regions.block,
            needs: regions.needs,
            palette: palette
        )
    }

    /// Renders the visible full-bleed sky cropped at the horizon line so
    /// tests can inspect the exact pixels shown behind widget content.
    static func renderImage(
        mood: CurfewWidgetSkyMood,
        palette: RestAppearancePreferences.Palette,
        date: Date = Date(),
        visibleSize: CGSize,
        isMedium: Bool,
        scale: CGFloat = 2
    ) -> CGImage? {
        guard visibleSize.width > 0, visibleSize.height > 0 else { return nil }
        let horizonPalette = HorizonPalette(palette)
        let clampedScale = min(max(scale, 1), 2)
        let sky = skySize(for: visibleSize)
        let pixelWidth = max(1, Int((sky.width * clampedScale).rounded()))
        let pixelHeight = max(1, Int((sky.height * clampedScale).rounded()))
        let frame = mood.horizonFrame(isMedium: isMedium, date: date)
        let quiet = hush(
            for: frame,
            size: visibleSize,
            isMedium: isMedium,
            palette: horizonPalette
        )
        guard let fullImage = HorizonRenderer.image(
            frame: frame,
            bandPhase: HorizonBandPhase.resting,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            palette: horizonPalette,
            hush: quiet
        ) else { return nil }
        let visibleHeight = max(
            1,
            min(pixelHeight, Int((visibleSize.height * clampedScale).rounded()))
        )
        return fullImage.cropping(
            to: CGRect(x: 0, y: 0, width: pixelWidth, height: visibleHeight)
        )
    }

    var body: some View {
        if isFullColor {
            GeometryReader { proxy in
                renderedSky(size: proxy.size)
            }
            .clipped()
            .accessibilityHidden(true)
        } else {
            Color.clear
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func renderedSky(size: CGSize) -> some View {
        let horizonPalette = HorizonPalette(palette)
        let sky = Self.skySize(for: size)
        let scale = min(max(displayScale, 1), 2)
        let pixelWidth = max(1, Int((sky.width * scale).rounded()))
        let pixelHeight = max(1, Int((sky.height * scale).rounded()))
        let frame = mood.horizonFrame(isMedium: isMedium, date: date)
        let quiet = Self.hush(
            for: frame,
            size: size,
            isMedium: isMedium,
            palette: horizonPalette
        )

        if size.width > 0,
           size.height > 0,
           let image = HorizonRenderer.image(
               frame: frame,
               bandPhase: HorizonBandPhase.resting,
               pixelWidth: pixelWidth,
               pixelHeight: pixelHeight,
               palette: horizonPalette,
               hush: quiet
           ) {
            Image(decorative: image, scale: scale)
                .resizable()
                .interpolation(.none)
                .frame(width: sky.width, height: sky.height)
                .overlay {
                    CurfewWidgetSkyAccents(
                        palette: palette,
                        mood: mood,
                        frame: frame,
                        size: sky
                    )
                }
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
        } else {
            let ground = horizonPalette.ground(elevation: mood.elevation)
            Color(red: ground.red, green: ground.green, blue: ground.blue)
        }
    }
}
