import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Interactive 24-hour time-of-day scrubber tinted with the active
/// `HorizonPalette`. Dragging sweeps the live sky continuously across morning,
/// noon, dusk, and night; double-clicking resets to the scene's default hour.
struct HorizonTimeScrubber: View {
    @Binding var scrubHour: Double?
    let defaultHour: Double
    let palette: HorizonPalette
    let formattedTime: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let detents: [Double] = [7.0, 12.0, 18.0, 21 + 41.0 / 60.0]

    private var activeHour: Double {
        scrubHour ?? defaultHour
    }

    var body: some View {
        HStack(spacing: CurfewSpacing.small) {
            track
                .frame(width: 156, height: 22)
            Text(formattedTime)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.92))
                .frame(width: 56, alignment: .leading)
                .contentTransition(reduceMotion ? .identity : .numericText())
            if scrubHour != nil {
                Button {
                    withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
                        scrubHour = nil
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SundownPalette.warmWhite.opacity(0.75))
                        .padding(4)
                        .background(SundownPalette.warmWhite.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Reset time")
                .accessibilityLabel("Reset time")
                .transition(
                    reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8))
                )
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: scrubHour != nil
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Time of day")
        .accessibilityValue(formattedTime)
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? 0.5 : -0.5
            let next = (activeHour + delta).truncatingRemainder(dividingBy: 24)
            scrubHour = next < 0 ? next + 24 : next
        }
        .accessibilityIdentifier("studio-time-scrubber")
    }

    private var track: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let progress = min(1, max(0, activeHour / 24.0))
            let thumbX = progress * (width - 14) + 7
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(skyGradient)
                    .frame(height: 8)
                    .overlay {
                        Capsule().strokeBorder(
                            SundownPalette.warmWhite.opacity(0.24), lineWidth: 0.75
                        )
                    }
                ForEach(Self.detents, id: \.self) { hour in
                    let detentX = (hour / 24.0) * (width - 14) + 7
                    Circle()
                        .fill(SundownPalette.warmWhite.opacity(0.45))
                        .frame(width: 2.5, height: 2.5)
                        .position(x: detentX, y: proxy.size.height / 2)
                }
                thumbIcon
                    .position(x: thumbX, y: proxy.size.height / 2)
                    .animation(
                        CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                        value: activeHour
                    )
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = min(1, max(0, (value.location.x - 7) / max(1, width - 14)))
                        scrubHour = Self.snappedHour(fraction * 24.0)
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
                    scrubHour = nil
                }
            }
        }
    }

    private var thumbIcon: some View {
        let isNight = activeHour < 6.0 || activeHour >= 18.8
        return ZStack {
            Circle()
                .fill(SundownPalette.warmWhite)
                .frame(width: 14, height: 14)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            Image(systemName: isNight ? "moon.fill" : "sun.max.fill")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(isNight ? color(palette.night[1]) : CurfewTheme.accentFill)
        }
    }

    private var skyGradient: LinearGradient {
        let stops: [Color] = [
            color(palette.night[1]),
            color(palette.dusk[2]),
            color(palette.lastHour[2]),
            color(palette.day[1]),
            color(palette.lastHour[1]),
            color(palette.dusk[1]),
            color(palette.night[1])
        ]
        return LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
    }

    private func color(_ rgb: HorizonRGB) -> Color {
        Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private static func snappedHour(_ raw: Double) -> Double {
        for detent in detents where abs(raw - detent) < 0.28 {
            return detent
        }
        return raw
    }
}
