import CurfewKit
import SwiftUI
import WidgetKit

/// Editorial serif desktop widget face aligned with ``CurfewTheme`` surfaces
/// and ink, using an upright phase label, generous whitespace, and serif
/// tabular numerals with no masthead wordmark or decorative rule.
struct CurfewWidgetBroadsheetFace: View {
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

    private var warningInk: Color {
        isLight
            ? Color(red: 0.518, green: 0.337, blue: 0.145)
            : Color(red: 0.878, green: 0.663, blue: 0.365)
    }

    var body: some View {
        let headerColor = presentation.phase == .warning ? warningInk : muted

        ZStack {
            if includesBackground {
                CurfewWidgetBroadsheetBackground(colorScheme: colorScheme)
            }
            VStack(alignment: .leading, spacing: 0) {
                if presentation.headline != presentation.phaseLabel {
                    Text(presentation.phaseLabel)
                        .font(.system(size: 12.5, weight: .medium, design: .serif))
                        .foregroundStyle(headerColor)
                }
                Spacer(minLength: 8)
                headlineView
                Text(presentation.line)
                    .font(.system(size: isMedium ? 13.5 : 11.5, design: .serif))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .padding(
                        .trailing,
                        isMedium && presentation.showsMoreTimeAction(isMedium: true)
                            ? 96 : 0
                    )
                    .padding(.top, 3)
            }
            .padding(isMedium ? 18 : 15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var headlineView: some View {
        let size: CGFloat = isMedium ? 54 : 40
        let font = Font.system(size: size, weight: .regular, design: .serif)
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
                .font(.system(size: isMedium ? 28 : 20, weight: .regular, design: .serif))
                .foregroundStyle(foreground)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
        }
    }
}

/// Adaptive raised light surface / dark canvas backing Broadsheet.
struct CurfewWidgetBroadsheetBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        if colorScheme == .light {
            Color(red: 0.988, green: 0.980, blue: 0.969)
        } else {
            Color(red: 0.125, green: 0.118, blue: 0.114)
        }
    }
}
