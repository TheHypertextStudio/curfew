import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// Celestial sundial arc desktop widget face derived from the chosen
/// `HorizonPalette`. The sun (or moon while locked) travels along a dashed
/// semicircular arc over the countdown.
struct CurfewWidgetOrbitalFace: View {
    let presentation: CurfewWidgetPresentation
    let isMedium: Bool
    var includesBackground = false

    var body: some View {
        let foreground = AtmospherePalette.warmWhite
        let muted = AtmospherePalette.warmWhite.opacity(0.82)

        ZStack {
            if includesBackground {
                CurfewWidgetOrbitalBackground(
                    palette: presentation.palette,
                    elevation: presentation.skyMood.elevation
                )
            }
            arcGraphic
            VStack(alignment: isMedium ? .leading : .center, spacing: 2) {
                Spacer(minLength: 12)
                headlineView(foreground: foreground)
                Text(presentation.line)
                    .font(.system(size: isMedium ? 12.5 : 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(
                        .trailing,
                        isMedium && presentation.showsMoreTimeAction(isMedium: true)
                            ? 96 : 0
                    )
            }
            .padding(.horizontal, isMedium ? 18 : 14)
            .padding(.bottom, isMedium ? 15 : 14)
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: isMedium
                    ? .bottomLeading : .bottom
            )
        }
    }

    private var arcGraphic: some View {
        Canvas { context, size in
            let radius = isMedium
                ? min(size.width * 0.28, size.height * 0.40)
                : min(size.width * 0.38, size.height * 0.36)
            let center = CGPoint(x: size.width / 2, y: size.height * (isMedium ? 0.54 : 0.52))
            var arc = Path()
            arc.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(180),
                endAngle: .degrees(0),
                clockwise: false
            )
            context.stroke(
                arc,
                with: .color(AtmospherePalette.warmWhite.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1.5, dash: [3, 4])
            )
            var rule = Path()
            rule.move(to: CGPoint(x: center.x - radius - 14, y: center.y))
            rule.addLine(to: CGPoint(x: center.x + radius + 14, y: center.y))
            context.stroke(
                rule,
                with: .color(AtmospherePalette.warmWhite.opacity(0.18)),
                lineWidth: 1
            )

            let angle = Double.pi * (1 - presentation.dayProgress)
            let orb = CGPoint(
                x: center.x + radius * cos(angle),
                y: center.y - radius * sin(angle)
            )
            let orbColor = presentation.phase == .locked
                ? Color(red: 0.85, green: 0.89, blue: 1.0)
                : Color(red: 1.0, green: 0.84, blue: 0.48)
            let haloRect = CGRect(x: orb.x - 14, y: orb.y - 14, width: 28, height: 28)
            context.fill(Path(ellipseIn: haloRect), with: .color(orbColor.opacity(0.26)))
            let dotRadius: CGFloat = presentation.phase == .locked ? 5.5 : 7
            let dotRect = CGRect(
                x: orb.x - dotRadius, y: orb.y - dotRadius,
                width: dotRadius * 2, height: dotRadius * 2
            )
            context.fill(Path(ellipseIn: dotRect), with: .color(orbColor))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func headlineView(foreground: Color) -> some View {
        let size: CGFloat = isMedium ? 40 : 30
        let font = Font.system(size: size, weight: .semibold, design: .rounded)
        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText(countsDown: true))
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        } else {
            Text(presentation.headline)
                .font(.system(size: isMedium ? 24 : 18, weight: .bold, design: .rounded))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

/// Palette-derived vertical gradient backing the Orbital widget face.
struct CurfewWidgetOrbitalBackground: View {
    let palette: RestAppearancePreferences.Palette
    let elevation: Double

    var body: some View {
        let horizonPalette = HorizonPalette(palette)
        let top = horizonPalette.ramp(0.22, elevation: elevation)
        let bottom = horizonPalette.ground(elevation: elevation)
        LinearGradient(
            colors: [
                Color(red: top.red, green: top.green, blue: top.blue),
                Color(red: bottom.red, green: bottom.green, blue: bottom.blue)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
