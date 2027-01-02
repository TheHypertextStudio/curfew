import CurfewKit
import Foundation
import WidgetKit

/// WidgetKit `AppIntentTimelineProvider` that reads the settings and live state
/// the app mirrors into the App Group container, applies any per-widget palette
/// override, and hands them to ``CurfewWidgetTimeline``.
struct CurfewWidgetProvider: AppIntentTimelineProvider {
    private struct MirroredState {
        let settings: CurfewSettings
        let live: CurfewWidgetLiveState?
        let palette: RestAppearancePreferences.Palette
        let voice: RestAppearancePreferences.Voice
        let customLockedHeadline: String?
        let weekRhythm: [WidgetDayRhythm]
        let isPlusUnlocked: Bool
    }

    /// Returns the safe placeholder entry rendered in the widget
    /// gallery and during data-loading transitions.
    func placeholder(in _: Context) -> CurfewWidgetEntry {
        .placeholder
    }

    /// Single-shot snapshot for the widget picker preview. Reads live
    /// settings so the gallery mirrors the user's real schedule.
    func snapshot(
        for configuration: CurfewWidgetConfigurationIntent,
        in _: Context
    ) async -> CurfewWidgetEntry {
        let now = Date()
        let state = Self.mirroredState()
        let palette = configuration.palette
            .resolvedPalette(appPalette: state.palette)
            .effective(isPlusUnlocked: state.isPlusUnlocked)
        let face = configuration.face.style.effective(isPlusUnlocked: state.isPlusUnlocked)
        let voice = configuration.voice.choice.resolved(appVoice: state.voice)
        let forecast = CurfewWidgetForecast(
            now: now,
            schedule: state.settings.schedule,
            warningIntervals: state.settings.warningIntervals,
            live: state.live
        )
        return CurfewWidgetEntry(
            forecast.moment(at: now),
            palette: palette,
            voice: voice,
            customLockedHeadline: state.customLockedHeadline,
            face: face,
            weekRhythm: state.weekRhythm
        )
    }

    func timeline(
        for configuration: CurfewWidgetConfigurationIntent,
        in _: Context
    ) async -> Timeline<CurfewWidgetEntry> {
        let now = Date()
        let state = Self.mirroredState()
        let palette = configuration.palette
            .resolvedPalette(appPalette: state.palette)
            .effective(isPlusUnlocked: state.isPlusUnlocked)
        let face = configuration.face.style.effective(isPlusUnlocked: state.isPlusUnlocked)
        let voice = configuration.voice.choice.resolved(appVoice: state.voice)
        let timeline = CurfewWidgetTimeline(
            now: now,
            schedule: state.settings.schedule,
            warningIntervals: state.settings.warningIntervals,
            live: state.live
        )
        return Timeline(
            entries: timeline.moments.map {
                CurfewWidgetEntry(
                    $0,
                    palette: palette,
                    voice: voice,
                    customLockedHeadline: state.customLockedHeadline,
                    face: face,
                    weekRhythm: state.weekRhythm
                )
            },
            policy: .after(timeline.reloadDate)
        )
    }

    /// What the widget shows at any moment, from the state the app last
    /// mirrored. The Control Center control reads the same.
    static func forecast(at now: Date) -> CurfewWidgetForecast {
        let state = mirroredState()
        return CurfewWidgetForecast(
            now: now,
            schedule: state.settings.schedule,
            warningIntervals: state.settings.warningIntervals,
            live: state.live
        )
    }

    private static func mirroredState() -> MirroredState {
        let store = WidgetSharedStateStore()
        let snapshot = store.loadEnforcement()
        let live = snapshot.map {
            CurfewWidgetLiveState(
                phase: $0.phase,
                minutesRemaining: $0.minutesRemaining,
                lockDate: $0.lockDate,
                unlockDate: $0.unlockDate,
                updatedAt: $0.updatedAt,
                deadline: $0.deadline,
                overrideUntil: $0.overrideUntil,
                isCountdownPaused: $0.isCountdownPaused
            )
        }
        return MirroredState(
            settings: store.loadSettings(),
            live: live,
            palette: snapshot?.palette ?? .sundown,
            voice: snapshot?.voice ?? .standard,
            customLockedHeadline: snapshot?.customLockedHeadline,
            weekRhythm: snapshot?.weekRhythm ?? [],
            isPlusUnlocked: snapshot?.isPlusUnlocked ?? false
        )
    }
}
