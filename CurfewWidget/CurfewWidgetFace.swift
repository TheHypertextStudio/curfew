import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// Size variant for ``CurfewWidgetFace``.
enum CurfewWidgetFaceSize {
    case small
    case medium
}

/// The widget's face for the small and medium sizes. In full-color mode the
/// countdown and status line form one tight lockup above Curfew's quiet
/// horizon ground; in tinted mode it switches to a clean native symbol-and-type
/// hierarchy.
struct CurfewWidgetFace<MoreTimeAction: View>: View {
    let presentation: CurfewWidgetPresentation
    let size: CurfewWidgetFaceSize
    let isFullColor: Bool
    let includesBackground: Bool
    private let moreTimeAction: () -> MoreTimeAction

    init(
        presentation: CurfewWidgetPresentation,
        size: CurfewWidgetFaceSize,
        isFullColor: Bool = true,
        includesBackground: Bool = false,
        @ViewBuilder moreTimeAction: @escaping () -> MoreTimeAction
    ) {
        self.presentation = presentation
        self.size = size
        self.isFullColor = isFullColor
        self.includesBackground = includesBackground
        self.moreTimeAction = moreTimeAction
    }

    private var isMedium: Bool {
        size == .medium
    }

    private var horizontalPadding: CGFloat {
        isMedium ? 18 : 14
    }

    private var showsAction: Bool {
        presentation.showsMoreTimeAction(isMedium: isMedium)
    }

    var body: some View {
        ZStack {
            faceContent
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(presentation.accessibilityLabel)
            if showsAction {
                moreTimeOverlay
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var faceContent: some View {
        ZStack {
            if includesBackground {
                CurfewWidgetSky(
                    mood: presentation.skyMood,
                    palette: presentation.palette,
                    date: presentation.date,
                    isMedium: isMedium,
                    isFullColor: isFullColor
                )
            }
            if isFullColor {
                fullColorContent
            } else {
                tintedContent
            }
        }
    }

    private var moreTimeOverlay: some View {
        GeometryReader { proxy in
            let groundHeight = proxy.size.height * HorizonGeometry.horizon
            let alignment: Alignment = isFullColor ? .bottomLeading : .topTrailing
            let bottomPadding = isFullColor ? max(8, (groundHeight - 24) / 2) : 0
            let topPadding: CGFloat = isFullColor ? 0 : 18
            moreTimeAction()
                .padding(.leading, isFullColor ? horizontalPadding : 0)
                .padding(.trailing, isFullColor ? 0 : 18)
                .padding(.bottom, bottomPadding)
                .padding(.top, topPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        }
    }

    private var fullColorContent: some View {
        GeometryReader { proxy in
            let groundHeight = proxy.size.height * HorizonGeometry.horizon
            let bottomPadding = groundHeight + (isMedium ? 12 : 10)
            let trailingPadding = max(
                horizontalPadding,
                proxy.size.width * (isMedium ? 0.24 : 0.16)
            )

            lockup(fullColor: true)
                .padding(.bottom, bottomPadding)
                .padding(.leading, horizontalPadding)
                .padding(.trailing, trailingPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .overlay(alignment: .topLeading) {
                    if presentation.isPaused {
                        pausedLabel
                            .padding(.top, isMedium ? 14 : 11)
                            .padding(.leading, horizontalPadding)
                    }
                }
        }
    }

    private var tintedContent: some View {
        let padding: CGFloat = isMedium ? 18 : 16
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: presentation.statusSymbol)
                    .font(.system(size: isMedium ? 22 : 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .widgetAccentable()
                if presentation.isPaused {
                    Text(
                        CurfewWidgetStrings.string(
                            "Paused",
                            comment: "Badge indicating an hours-based countdown is paused."
                        )
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            lockup(fullColor: false)
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private var pausedLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "pause.fill")
                .font(.system(size: 8.5, weight: .semibold))
            Text(
                CurfewWidgetStrings.string(
                    "Paused",
                    comment: "Badge indicating an hours-based countdown is paused."
                )
            )
            .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(AtmospherePalette.warmWhite.opacity(0.90))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(AtmospherePalette.warmWhite.opacity(0.14), in: Capsule())
    }

    private func lockup(fullColor: Bool) -> some View {
        let spacing: CGFloat = presentation.headlineIsCountdown
            ? (isMedium ? -4 : -2)
            : 3
        return VStack(alignment: .leading, spacing: spacing) {
            headline(fullColor: fullColor)
            statusLine(fullColor: fullColor)
        }
    }

    @ViewBuilder
    private func headline(fullColor: Bool) -> some View {
        let countdownSize: CGFloat = isMedium ? 52 : 40
        let statementSize: CGFloat = isMedium ? 30 : 22
        let countdownFont = Font.system(size: countdownSize, weight: .semibold, design: .rounded)
        let textColor: Color = fullColor ? AtmospherePalette.warmWhite : .primary

        if let liveRange = presentation.liveCountdownRange {
            Text(timerInterval: liveRange, countsDown: true, showsHours: true)
                .font(countdownFont)
                .monospacedDigit()
                // Mild negative tracking keeps wide digits readable while preventing
                // tabular `1` glyphs from opening distracting gaps in `10:00:00` → `9:59:59`.
                .tracking(-0.01 * countdownSize)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText(countsDown: true))
                .modifier(WidgetAccentModifier(enabled: !fullColor))
        } else if presentation.headlineIsCountdown {
            Text(presentation.headline)
                .font(countdownFont)
                .monospacedDigit()
                .tracking(-0.01 * countdownSize)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .modifier(WidgetAccentModifier(enabled: !fullColor))
        } else {
            Text(presentation.headline)
                .font(.system(size: statementSize, weight: .bold, design: .rounded))
                .foregroundStyle(textColor)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func statusLine(fullColor: Bool) -> some View {
        let fontSize: CGFloat = isMedium ? 13.5 : 11.5
        let color: Color = fullColor ? AtmospherePalette.warmWhite.opacity(0.92) : .secondary
        if isMedium {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: presentation.statusSymbol)
                    .font(.system(size: fontSize - 0.5, weight: .medium))
                Text(presentation.line)
                    .font(.system(size: fontSize, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .foregroundStyle(color)
        } else {
            Text(presentation.line)
                .font(.system(size: fontSize, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(2)
                .minimumScaleFactor(0.88)
        }
    }
}

extension CurfewWidgetFace where MoreTimeAction == EmptyView {
    init(
        presentation: CurfewWidgetPresentation,
        size: CurfewWidgetFaceSize,
        isFullColor: Bool = true,
        includesBackground: Bool = false
    ) {
        self.init(
            presentation: presentation,
            size: size,
            isFullColor: isFullColor,
            includesBackground: includesBackground
        ) {
            EmptyView()
        }
    }
}

/// Compact capsule label used by the Medium warning action button.
/// Kept outside `AppIntents` so unit and snapshot tests can render it directly.
struct CurfewMoreTimePillLabel: View {
    let isFullColor: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "plus.circle")
                .font(.system(size: 11, weight: .semibold))
            Text(
                CurfewWidgetStrings.string(
                    "More time",
                    comment: "Medium warning widget button asking for more time."
                )
            )
            .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(isFullColor ? AtmospherePalette.warmWhite.opacity(0.95) : .primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            isFullColor
                ? AnyShapeStyle(AtmospherePalette.warmWhite.opacity(0.16))
                : AnyShapeStyle(.fill.tertiary),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(
                isFullColor
                    ? AtmospherePalette.warmWhite.opacity(0.24)
                    : Color.secondary.opacity(0.25),
                lineWidth: 0.75
            )
        )
        .modifier(WidgetAccentModifier(enabled: !isFullColor))
    }
}

private struct WidgetAccentModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.widgetAccentable()
        } else {
            content
        }
    }
}
