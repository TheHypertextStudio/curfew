import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Optional atmospheric accents drawn above the stepped Horizon image for
/// special desktop widget palettes: an Eclipse corona during warning, Aurora
/// ribbons at night, and subtle Forest fireflies after dark.
struct CurfewWidgetSkyAccents: View {
    let palette: RestAppearancePreferences.Palette
    let mood: CurfewWidgetSkyMood
    let frame: HorizonFrame
    let size: CGSize

    var body: some View {
        ZStack {
            if palette == .eclipse, mood.phase == .warning {
                eclipseCorona
            }
            if palette == .aurora, mood.isNight {
                auroraRibbons
            }
            if palette == .forest, mood.isNight {
                fireflies
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var eclipseCorona: some View {
        let radius = max(12, size.height * HorizonGeometry.sunRadius)
        let centerX = size.width * frame.sun.x
        let centerY = size.height * (1 - frame.sun.y)
        return ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.78, blue: 0.36).opacity(0.62),
                            Color(red: 0.96, green: 0.48, blue: 0.20).opacity(0.24),
                            .clear
                        ],
                        center: .center,
                        startRadius: radius * 0.78,
                        endRadius: radius * 2.15
                    )
                )
                .frame(width: radius * 4.3, height: radius * 4.3)
            Circle()
                .strokeBorder(
                    Color(red: 1.0, green: 0.85, blue: 0.52).opacity(0.95),
                    lineWidth: max(1.5, radius * 0.14)
                )
                .frame(width: radius * 2.02, height: radius * 2.02)
            Circle()
                .fill(Color(red: 0.03, green: 0.025, blue: 0.06))
                .frame(width: radius * 1.82, height: radius * 1.82)
        }
        .position(x: centerX, y: centerY)
        .mask(
            Rectangle()
                .padding(.bottom, size.height * HorizonGeometry.horizon)
        )
    }

    private var auroraRibbons: some View {
        Canvas { context, canvasSize in
            let horizonLimit = canvasSize.height * (1 - HorizonGeometry.horizon)
            var ribbon = Path()
            let baseline = horizonLimit * 0.32
            ribbon.move(to: CGPoint(x: canvasSize.width * 0.22, y: baseline + 10))
            ribbon.addCurve(
                to: CGPoint(x: canvasSize.width + 10, y: baseline - 10),
                control1: CGPoint(x: canvasSize.width * 0.46, y: baseline - 22),
                control2: CGPoint(x: canvasSize.width * 0.74, y: baseline + 18)
            )
            let gradient = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [
                    Color(red: 0.14, green: 0.88, blue: 0.62).opacity(0.0),
                    Color(red: 0.16, green: 0.90, blue: 0.62).opacity(0.52),
                    Color(red: 0.56, green: 0.34, blue: 0.90).opacity(0.46),
                    Color(red: 0.16, green: 0.84, blue: 0.68).opacity(0.26)
                ]),
                startPoint: CGPoint(x: canvasSize.width * 0.22, y: 0),
                endPoint: CGPoint(x: canvasSize.width, y: horizonLimit * 0.62)
            )
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 10))
                layer.stroke(ribbon, with: gradient, lineWidth: max(16, canvasSize.height * 0.15))
            }
        }
        .mask(
            LinearGradient(
                colors: [.white, .white.opacity(0.45), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .padding(.bottom, size.height * HorizonGeometry.horizon)
        )
    }

    private struct FireflySpot {
        let unitX: CGFloat
        let unitY: CGFloat
        let radius: CGFloat
    }

    private var fireflies: some View {
        let spots = [
            FireflySpot(unitX: 0.60, unitY: 0.26, radius: 1.4),
            FireflySpot(unitX: 0.68, unitY: 0.48, radius: 1.2),
            FireflySpot(unitX: 0.76, unitY: 0.20, radius: 1.5),
            FireflySpot(unitX: 0.86, unitY: 0.42, radius: 1.2),
            FireflySpot(unitX: 0.66, unitY: 0.16, radius: 1.1),
            FireflySpot(unitX: 0.79, unitY: 0.36, radius: 1.3),
            FireflySpot(unitX: 0.90, unitY: 0.24, radius: 1.1)
        ]
        return ZStack {
            ForEach(Array(spots.enumerated()), id: \.offset) { _, spot in
                let glow = spot.radius * 6.0
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.98, green: 0.93, blue: 0.58).opacity(0.75),
                                    Color(red: 0.96, green: 0.91, blue: 0.55).opacity(0)
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: glow * 0.5
                            )
                        )
                        .frame(width: glow, height: glow)
                    Circle()
                        .fill(Color(red: 1.0, green: 0.96, blue: 0.76))
                        .frame(width: spot.radius * 1.6, height: spot.radius * 1.6)
                }
                .position(x: size.width * spot.unitX, y: size.height * spot.unitY)
            }
        }
    }
}
