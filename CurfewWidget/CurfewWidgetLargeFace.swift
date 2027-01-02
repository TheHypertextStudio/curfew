import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// `.systemLarge` widget face pairing the chosen Small/Medium face on top
/// with a calm seven-day curfew rhythm strip underneath. Kept free of
/// `AppIntents` so unit and snapshot tests can render it directly.
struct CurfewWidgetLargeFace<MoreTimeAction: View>: View {
    let presentation: CurfewWidgetPresentation
    let faceStyle: CurfewWidgetFaceStyle
    let weekRhythm: [WidgetDayRhythm]
    let isFullColor: Bool
    var includesBackground = false
    private let moreTimeAction: () -> MoreTimeAction
    @Environment(\.colorScheme) private var colorScheme

    init(
        presentation: CurfewWidgetPresentation,
        faceStyle: CurfewWidgetFaceStyle,
        weekRhythm: [WidgetDayRhythm],
        isFullColor: Bool = true,
        includesBackground: Bool = false,
        @ViewBuilder moreTimeAction: @escaping () -> MoreTimeAction
    ) {
        self.presentation = presentation
        self.faceStyle = faceStyle
        self.weekRhythm = weekRhythm
        self.isFullColor = isFullColor
        self.includesBackground = includesBackground
        self.moreTimeAction = moreTimeAction
    }

    private var usesLightPaper: Bool {
        isFullColor && colorScheme == .light && (faceStyle == .studio || faceStyle == .broadsheet)
    }

    private var days: [WidgetDayRhythm] {
        weekRhythm.isEmpty ? WidgetDayRhythm.placeholderWeek : weekRhythm
    }

    private var primaryInk: Color {
        if !isFullColor { return .primary }
        return usesLightPaper
            ? Color(red: 0.188, green: 0.165, blue: 0.149)
            : AtmospherePalette.warmWhite
    }

    private var mutedInk: Color {
        if !isFullColor { return .secondary }
        return usesLightPaper
            ? Color(red: 0.412, green: 0.369, blue: 0.337)
            : AtmospherePalette.warmWhite.opacity(0.68)
    }

    var body: some View {
        let summary = WidgetDayRhythm.summaryLine(for: weekRhythm)
        VStack(spacing: 0) {
            CurfewWidgetFace(
                presentation: presentation,
                size: .medium,
                faceStyle: faceStyle,
                isFullColor: isFullColor,
                includesBackground: true,
                moreTimeAction: moreTimeAction
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            rhythmPanel(summary: summary)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(panelBackground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var panelBackground: some View {
        if !isFullColor {
            Color.clear
        } else if usesLightPaper {
            Rectangle().fill(Color(red: 0.933, green: 0.918, blue: 0.894))
        } else if faceStyle == .studio || faceStyle == .broadsheet {
            Rectangle().fill(Color(red: 0.153, green: 0.141, blue: 0.133))
        } else if includesBackground {
            let ground = HorizonPalette(presentation.palette)
                .ground(elevation: presentation.skyMood.elevation)
            Color(red: ground.red, green: ground.green, blue: ground.blue)
        } else {
            Color.black.opacity(0.28)
        }
    }

    private var headingFont: Font {
        .system(
            size: 13,
            weight: faceStyle == .broadsheet ? .medium : .semibold,
            design: faceStyle == .broadsheet ? .serif : .default
        )
    }

    private var summaryFont: Font {
        .system(size: 11.5, weight: .medium, design: faceStyle == .broadsheet ? .serif : .default)
    }

    private func rhythmPanel(summary: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(
                    CurfewWidgetStrings.string(
                        "This week's rhythm",
                        comment: "Large widget section heading above the seven-day bar chart."
                    )
                )
                .font(headingFont)
                .foregroundStyle(primaryInk)
                Spacer()
                Text(summary)
                    .font(summaryFont)
                    .monospacedDigit()
                    .foregroundStyle(mutedInk)
                    .lineLimit(1)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(days.prefix(7).enumerated()), id: \.offset) { _, day in
                    dayColumn(day)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(summary).")
        }
    }

    private func dayColumn(_ day: WidgetDayRhythm) -> some View {
        let color = barColor(for: day.outcome)
        let barHeight = max(8, 86 * day.fillRatio)
        let isQuietDay = day.outcome == .upcoming || day.outcome == .dayOff
        let trackFill = usesLightPaper
            ? Color.black.opacity(0.05)
            : Color.white.opacity(isFullColor ? 0.06 : 0.08)
        let trackStroke = usesLightPaper
            ? Color.black.opacity(0.08)
            : Color.white.opacity(isFullColor ? 0.10 : 0.14)
        return VStack(spacing: 5) {
            Image(systemName: symbolName(for: day.outcome))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isQuietDay ? mutedInk.opacity(0.45) : color)
                .frame(height: 11)
            ZStack(alignment: .bottom) {
                if isQuietDay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(trackStroke, lineWidth: 0.75)
                        .frame(height: 86)
                    if day.outcome == .dayOff {
                        Circle()
                            .fill(mutedInk.opacity(0.36))
                            .frame(width: 6, height: 6)
                            .padding(.bottom, 6)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(trackFill)
                        .frame(height: 86)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(color.opacity(0.90))
                        .frame(height: barHeight)
                        .padding(2)
                }
            }
            Text(day.weekdayShort)
                .font(.system(size: 11, weight: day.outcome == .today ? .bold : .medium))
                .foregroundStyle(day.outcome == .today ? primaryInk : mutedInk)
                .lineLimit(1)
            Text(day.endLabel ?? "—")
                .font(.system(size: 9, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(mutedInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func barColor(for outcome: WidgetDayRhythm.Outcome) -> Color {
        if !isFullColor { return .primary }
        if faceStyle == .studio || faceStyle == .broadsheet {
            return paperBarColor(for: outcome)
        }
        return switch outcome {
        case .respected: AtmospherePalette.warmWhite.opacity(0.76)
        case .extended: Color(red: 0.93, green: 0.67, blue: 0.37)
        case .overridden: Color(red: 0.85, green: 0.44, blue: 0.36)
        case .today: AtmospherePalette.warmWhite.opacity(0.94)
        case .dayOff: AtmospherePalette.warmWhite.opacity(0.32)
        case .upcoming: AtmospherePalette.warmWhite.opacity(0.20)
        }
    }

    private func paperBarColor(for outcome: WidgetDayRhythm.Outcome) -> Color {
        usesLightPaper ? lightPaperBarColor(for: outcome) : darkPaperBarColor(for: outcome)
    }

    private func lightPaperBarColor(for outcome: WidgetDayRhythm.Outcome) -> Color {
        switch outcome {
        case .respected: Color(red: 0.365, green: 0.478, blue: 0.373)
        case .extended: Color(red: 0.608, green: 0.408, blue: 0.165)
        case .overridden: Color(red: 0.608, green: 0.310, blue: 0.188)
        case .today: Color(red: 0.290, green: 0.255, blue: 0.227)
        case .dayOff: mutedInk.opacity(0.45)
        case .upcoming: mutedInk.opacity(0.28)
        }
    }

    private func darkPaperBarColor(for outcome: WidgetDayRhythm.Outcome) -> Color {
        switch outcome {
        case .respected: Color(red: 0.565, green: 0.706, blue: 0.573)
        case .extended: Color(red: 0.878, green: 0.663, blue: 0.365)
        case .overridden: Color(red: 0.800, green: 0.545, blue: 0.408)
        case .today: Color(red: 0.855, green: 0.816, blue: 0.784)
        case .dayOff: mutedInk.opacity(0.45)
        case .upcoming: mutedInk.opacity(0.28)
        }
    }

    private func symbolName(for outcome: WidgetDayRhythm.Outcome) -> String {
        switch outcome {
        case .respected: "checkmark"
        case .extended: "plus"
        case .overridden: "exclamationmark"
        case .today: "circle.fill"
        case .dayOff: "moon.zzz"
        case .upcoming: "minus"
        }
    }
}

extension CurfewWidgetLargeFace where MoreTimeAction == EmptyView {
    init(
        presentation: CurfewWidgetPresentation,
        faceStyle: CurfewWidgetFaceStyle,
        weekRhythm: [WidgetDayRhythm],
        isFullColor: Bool = true,
        includesBackground: Bool = false
    ) {
        self.init(
            presentation: presentation,
            faceStyle: faceStyle,
            weekRhythm: weekRhythm,
            isFullColor: isFullColor,
            includesBackground: includesBackground
        ) {
            EmptyView()
        }
    }
}
