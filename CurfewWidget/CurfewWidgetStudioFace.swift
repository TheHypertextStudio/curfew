import CurfewKit
import SwiftUI
import WidgetKit

/// Industrial hardware-inspired desktop widget face with a matte surface,
/// glowing phase LED, monospaced tabular numerals, and a segmented day bar.
struct CurfewWidgetStudioFace: View {
    let presentation: CurfewWidgetPresentation
    let isMedium: Bool
    var includesBackground = false
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool {
        colorScheme == .light
    }

    private var ledColor: Color {
        switch presentation.phase {
        case .locked: Color(red: 0.90, green: 0.28, blue: 0.30)
        case .warning: Color(red: 0.96, green: 0.65, blue: 0.14)
        case .dayOff: Color(red: 0.19, green: 0.64, blue: 0.42)
        case .working, .released: Color(red: 0.91, green: 0.55, blue: 0.23)
        }
    }

    private var phaseTitle: String {
        switch presentation.phase {
        case .working: CurfewWidgetStrings.string("WORKING", comment: "Studio face phase tag.")
        case .warning: CurfewWidgetStrings.string("SOON", comment: "Studio face warning tag.")
        case .locked: CurfewWidgetStrings.string("LOCKED", comment: "Studio face locked tag.")
        case .released: CurfewWidgetStrings.string("OPEN", comment: "Studio face released tag.")
        case .dayOff: CurfewWidgetStrings.string("DAY OFF", comment: "Studio face day off tag.")
        }
    }

    var body: some View {
        let foreground: Color = isLight ? Color(red: 0.10, green: 0.10, blue: 0.11) : Color(
            red: 0.95, green: 0.94, blue: 0.91
        )
        let muted: Color = isLight ? Color(red: 0.39, green: 0.38, blue: 0.36) : Color(
            red: 0.59, green: 0.59, blue: 0.62
        )
        let track = isLight ? Color.black.opacity(0.11) : Color.white.opacity(0.12)

        ZStack {
            if includesBackground {
                CurfewWidgetStudioBackground(colorScheme: colorScheme)
            }
            VStack(alignment: .leading, spacing: 0) {
                headerRow(muted: muted)
                Spacer(minLength: 8)
                headlineView(foreground: foreground)
                Text(presentation.line)
                    .font(.system(size: isMedium ? 12.5 : 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 2)
                segmentedBar(track: track)
                    .padding(.top, 10)
            }
            .padding(isMedium ? 18 : 15)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func headerRow(muted: Color) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ledColor)
                .frame(width: 8, height: 8)
                .shadow(color: ledColor.opacity(0.65), radius: 4)
            Text(phaseTitle)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(muted)
            Spacer()
        }
    }

    @ViewBuilder
    private func headlineView(foreground: Color) -> some View {
        let size: CGFloat = isMedium ? 48 : 34
        let font = Font.system(size: size, weight: .semibold, design: .monospaced)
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
                .font(.system(size: isMedium ? 26 : 19, weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
        }
    }

    private func segmentedBar(track: Color) -> some View {
        let count = isMedium ? 16 : 8
        let filled = Int((presentation.dayProgress * Double(count)).rounded())
        return HStack(spacing: 3) {
            ForEach(0 ..< count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(index < filled ? ledColor : track)
                    .frame(height: 8)
            }
        }
    }
}

/// Adaptive matte surface backing the Studio widget face.
struct CurfewWidgetStudioBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        if colorScheme == .light {
            Color(red: 0.94, green: 0.93, blue: 0.90)
        } else {
            Color(red: 0.11, green: 0.11, blue: 0.12)
        }
    }
}
