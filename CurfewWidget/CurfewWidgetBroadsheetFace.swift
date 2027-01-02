import CurfewKit
import SwiftUI
import WidgetKit

/// Editorial print desktop widget face using warm linen paper (or obsidian in
/// dark mode), a hairline masthead rule, serif display numerals, and italic captions.
struct CurfewWidgetBroadsheetFace: View {
    let presentation: CurfewWidgetPresentation
    let isMedium: Bool
    var includesBackground = false
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool {
        colorScheme == .light
    }

    private var phaseLabel: String {
        switch presentation.phase {
        case .working: CurfewWidgetStrings.string("Active", comment: "Broadsheet phase label.")
        case .warning: CurfewWidgetStrings.string("Evening", comment: "Broadsheet warning label.")
        case .locked: CurfewWidgetStrings.string("Closed", comment: "Broadsheet locked label.")
        case .released: CurfewWidgetStrings.string("Extended", comment: "Broadsheet release label.")
        case .dayOff: CurfewWidgetStrings.string("Sunday", comment: "Broadsheet day off label.")
        }
    }

    var body: some View {
        let foreground = isLight
            ? Color(red: 0.11, green: 0.10, blue: 0.09)
            : Color(red: 0.95, green: 0.93, blue: 0.89)
        let muted = isLight
            ? Color(red: 0.42, green: 0.39, blue: 0.35)
            : Color(red: 0.61, green: 0.58, blue: 0.54)
        let rule = foreground.opacity(0.22)

        ZStack {
            if includesBackground {
                CurfewWidgetBroadsheetBackground(colorScheme: colorScheme)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(
                        CurfewWidgetStrings.string(
                            "CURFEW",
                            comment: "Broadsheet masthead wordmark."
                        )
                    )
                    .font(.system(size: 10.5, weight: .semibold, design: .serif))
                    .tracking(1.6)
                    .foregroundStyle(muted)
                    Spacer()
                    Text(phaseLabel)
                        .font(.system(size: 11, weight: .regular, design: .serif))
                        .italic()
                        .foregroundStyle(muted)
                }
                .padding(.bottom, 7)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(rule).frame(height: 0.75)
                }

                Spacer(minLength: 8)
                headlineView(foreground: foreground)
                Text(presentation.line)
                    .font(.system(size: isMedium ? 13 : 11.5, design: .serif))
                    .italic()
                    .monospacedDigit()
                    .foregroundStyle(muted)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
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
    private func headlineView(foreground: Color) -> some View {
        let size: CGFloat = isMedium ? 52 : 38
        let font = Font.system(size: size, weight: .regular, design: .serif)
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
                .font(.system(size: isMedium ? 28 : 20, weight: .regular, design: .serif))
                .foregroundStyle(foreground)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
        }
    }
}

/// Adaptive linen paper / editorial obsidian surface backing Broadsheet.
struct CurfewWidgetBroadsheetBackground: View {
    let colorScheme: ColorScheme

    var body: some View {
        if colorScheme == .light {
            Color(red: 0.97, green: 0.95, blue: 0.92)
        } else {
            Color(red: 0.09, green: 0.09, blue: 0.10)
        }
    }
}
