import AppIntents
import SwiftUI
import WidgetKit

/// WidgetKit wrapper around ``CurfewWidgetFace``: picks the size, adapts to
/// macOS tinted/accented mode, and draws the full-bleed Horizon sky inside the
/// widget container background.
struct CurfewWidgetView: View {
    let entry: CurfewWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    private var isMedium: Bool {
        family != .systemSmall
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var presentation: CurfewWidgetPresentation {
        CurfewWidgetPresentation(
            phase: entry.phase,
            minutesRemaining: entry.minutesRemaining,
            lockDate: entry.lockDate,
            unlockDate: entry.unlockDate,
            dayMinutes: entry.dayMinutes,
            countdownRange: entry.countdownRange,
            isCountdownPaused: entry.isCountdownPaused,
            palette: entry.palette,
            voice: entry.voice,
            customLockedHeadline: entry.customLockedHeadline,
            date: entry.date
        )
    }

    var body: some View {
        let model = presentation
        Group {
            if family == .systemLarge {
                CurfewWidgetLargeFace(
                    presentation: model,
                    faceStyle: entry.face,
                    weekRhythm: entry.weekRhythm,
                    isFullColor: isFullColor,
                    includesBackground: true
                ) {
                    moreTimeButton
                }
            } else {
                CurfewWidgetFace(
                    presentation: model,
                    size: isMedium ? .medium : .small,
                    faceStyle: entry.face,
                    isFullColor: isFullColor
                ) {
                    moreTimeButton
                }
            }
        }
        .containerBackground(for: .widget) {
            backgroundView(for: model)
        }
    }

    private var moreTimeButton: some View {
        Button(intent: WidgetRequestExtensionIntent()) {
            CurfewMoreTimePillLabel(
                isFullColor: isFullColor,
                usesLightPaper: usesLightPaper
            )
        }
        .buttonStyle(.plain)
    }

    private var usesLightPaper: Bool {
        colorScheme == .light && (entry.face == .studio || entry.face == .broadsheet)
    }

    @ViewBuilder
    private func backgroundView(for model: CurfewWidgetPresentation) -> some View {
        if !isFullColor {
            Rectangle().fill(.fill.tertiary)
        } else {
            switch entry.face {
            case .horizon:
                CurfewWidgetSky(
                    mood: model.skyMood,
                    palette: model.palette,
                    date: entry.date,
                    isMedium: isMedium,
                    isFullColor: true
                )
            case .studio:
                CurfewWidgetStudioBackground(colorScheme: colorScheme)
            case .broadsheet:
                CurfewWidgetBroadsheetBackground(colorScheme: colorScheme)
            case .orbital:
                CurfewWidgetOrbitalBackground(
                    palette: model.palette,
                    elevation: model.skyMood.elevation
                )
            }
        }
    }
}
