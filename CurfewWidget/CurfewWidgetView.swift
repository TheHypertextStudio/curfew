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
        CurfewWidgetFace(
            presentation: model,
            size: isMedium ? .medium : .small,
            isFullColor: isFullColor
        ) {
            Button(intent: WidgetRequestExtensionIntent()) {
                CurfewMoreTimePillLabel(isFullColor: isFullColor)
            }
            .buttonStyle(.plain)
        }
        .containerBackground(for: .widget) {
            if isFullColor {
                CurfewWidgetSky(
                    mood: model.skyMood,
                    palette: model.palette,
                    date: entry.date,
                    isMedium: isMedium,
                    isFullColor: true
                )
            } else {
                Rectangle().fill(.fill.tertiary)
            }
        }
    }
}
