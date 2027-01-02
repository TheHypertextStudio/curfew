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
            if isMedium {
                mediumBody(foreground: foreground, muted: muted)
            } else {
                smallBody(foreground: foreground, muted: muted)
            }
        }
    }

    private func mediumBody(foreground: Color, muted: Color) -> some View {
        let showsAction = presentation.showsMoreTimeAction(isMedium: true)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                if presentation.headline != presentation.phaseLabel {
                    Text(presentation.phaseLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(muted)
                }
                Spacer(minLength: 4)
                headlineView(foreground: foreground)
                Text(presentation.line)
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

            arcGraphic
                .frame(width: 118, height: 74)
                .padding(.top, showsAction ? 26 : 12)
                .frame(maxHeight: .infinity, alignment: showsAction ? .bottom : .center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func smallBody(foreground: Color, muted: Color) -> some View {
        ZStack {
            arcGraphic
            VStack(alignment: .center, spacing: 2) {
                Spacer(minLength: 12)
                headlineView(foreground: foreground)
                Text(presentation.line)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var orbProgress: Double {
        presentation.phase == .locked ? presentation.nightProgress : presentation.dayProgress
    }

    private var arcGraphic: some View {
        Canvas { context, size in
            let radius = isMedium
                ? min(size.width * 0.44, size.height * 0.72)
                : min(size.width * 0.38, size.height * 0.36)
            let center = CGPoint(
                x: size.width / 2,
                y: isMedium ? size.height * 0.80 : size.height * 0.52
            )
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
            rule.move(to: CGPoint(x: center.x - radius - (isMedium ? 6 : 14), y: center.y))
            rule.addLine(to: CGPoint(x: center.x + radius + (isMedium ? 6 : 14), y: center.y))
            context.stroke(
                rule,
                with: .color(AtmospherePalette.warmWhite.opacity(0.18)),
                lineWidth: 1
            )

            let angle = Double.pi * (1 - orbProgress)
            let orb = CGPoint(
                x: center.x + radius * cos(angle),
                y: center.y - radius * sin(angle)
            )
            let orbColor = presentation.phase == .locked
                ? Color(red: 0.85, green: 0.89, blue: 1.0)
                : Color(red: 1.0, green: 0.84, blue: 0.48)
            let haloSize: CGFloat = isMedium ? 24 : 28
            let haloRect = CGRect(
                x: orb.x - haloSize / 2,
                y: orb.y - haloSize / 2,
                width: haloSize,
                height: haloSize
            )
            context.fill(Path(ellipseIn: haloRect), with: .color(orbColor.opacity(0.26)))
            let dotRadius: CGFloat = presentation.phase == .locked ? 5.5 : 6.5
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
        if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText(countsDown: true))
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
