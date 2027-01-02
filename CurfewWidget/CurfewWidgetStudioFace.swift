import CurfewKit
import SwiftUI
import WidgetKit

/// Utility desktop widget face aligned with ``CurfewTheme`` neutrals and SF Pro
/// tabular figures, pairing a plain phase header with a continuous day bar.
struct CurfewWidgetStudioFace: View {
    let presentation: CurfewWidgetPresentation
    let isMedium: Bool
    var includesBackground = false
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool {
        colorScheme == .light
    }

    /// `CurfewWidget` cannot import the `Curfew` app target, so these mirror
    /// `CurfewTheme` RGB values directly to keep widgets matched to the app.
    private var foreground: Color {
        isLight
            ? Color(red: 0.188, green: 0.165, blue: 0.149)
            : Color(red: 0.957, green: 0.933, blue: 0.914)
    }

    private var muted: Color {
        isLight
            ? Color(red: 0.412, green: 0.369, blue: 0.337)
            : Color(red: 0.718, green: 0.671, blue: 0.631)
    }

    private var phaseAccent: Color {
        switch presentation.phase {
        case .warning:
            if isLight {
                Color(red: 0.518, green: 0.337, blue: 0.145)
            } else {
                Color(red: 0.878, green: 0.663, blue: 0.365)
            }
        case .working, .locked, .released, .dayOff:
            if isLight {
                Color(red: 0.608, green: 0.310, blue: 0.188)
            } else {
                Color(red: 0.800, green: 0.545, blue: 0.408)
            }
        }
    }

    var body: some View {
        let track = isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.11)
        let headerColor = presentation.phase == .warning ? phaseAccent : muted

        ZStack {
            if includesBackground {
                CurfewWidgetStudioBackground(colorScheme: colorScheme)
            }
            VStack(alignment: .leading, spacing: 0) {
                headerRow(color: headerColor)
                Spacer(minLength: 8)
                headlineView
                Text(presentation.line)
                    .font(.system(size: isMedium ? 13 : 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 2)
                progressBar(track: track)
                    .padding(.top, 10)
            }
            .padding(isMedium ? 18 : 15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func headerRow(color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: presentation.statusSymbol)
                .font(.system(size: 11.5, weight: .medium))
            if presentation.headline != presentation.phaseLabel {
                Text(presentation.phaseLabel)
                    .font(.system(size: 12, weight: .medium))
            }
            Spacer()
        }
        .foregroundStyle(color)
    }

    @ViewBuilder
    private var headlineView: some View {
        let size: CGFloat = isMedium ? 50 : 36
        let font = Font.system(size: size, weight: .semibold, design: .default)
        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(font)
                .monospacedDigit()
                .tracking(-0.02 * size)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText(countsDown: true))
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(font)
                .monospacedDigit()
                .tracking(-0.02 * size)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        } else {
            Text(presentation.headline)
                .font(.system(size: isMedium ? 26 : 19, weight: .semibold, design: .default))
                .foregroundStyle(foreground)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
        }
    }

    private func progressBar(track: Color) -> some View {
        let fraction = min(1, max(0, presentation.dayProgress))
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                if fraction > 0 {
                    Capsule()
                        .fill(phaseAccent)
                        .frame(width: max(4, proxy.size.width * fraction))
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Adaptive canvas surface matching `CurfewTheme.canvas` for the Studio face.
struct CurfewWidgetStudioBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        if colorScheme == .light {
            Color(red: 0.961, green: 0.953, blue: 0.941)
        } else {
            Color(red: 0.125, green: 0.118, blue: 0.114)
        }
    }
}
