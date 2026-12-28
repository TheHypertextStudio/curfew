import CurfewKit
import Foundation
import WidgetKit

/// WidgetKit `TimelineProvider` that reads the settings and live state the
/// app mirrors into the App Group container and hands them to
/// ``CurfewWidgetTimeline``, which decides every entry and the reload time.
struct CurfewWidgetProvider: TimelineProvider {
    private struct MirroredState {
        let settings: CurfewSettings
        let live: CurfewWidgetLiveState?
        let palette: RestAppearancePreferences.Palette
    }

    /// Returns the safe placeholder entry rendered in the widget
    /// gallery and during data-loading transitions.
    func placeholder(in _: Context) -> CurfewWidgetEntry {
        .placeholder
    }

    /// Single-shot snapshot for the widget picker preview. Reads live
    /// settings so the gallery mirrors the user's real schedule.
    func getSnapshot(in _: Context, completion: @escaping (CurfewWidgetEntry) -> Void) {
        let now = Date()
        let state = Self.mirroredState()
        let forecast = CurfewWidgetForecast(
            now: now,
            schedule: state.settings.schedule,
            warningIntervals: state.settings.warningIntervals,
            live: state.live
        )
        completion(CurfewWidgetEntry(forecast.moment(at: now), palette: state.palette))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<CurfewWidgetEntry>) -> Void) {
        let now = Date()
        let state = Self.mirroredState()
        let timeline = CurfewWidgetTimeline(
            now: now,
            schedule: state.settings.schedule,
            warningIntervals: state.settings.warningIntervals,
            live: state.live
        )
        completion(Timeline(
            entries: timeline.moments.map { CurfewWidgetEntry($0, palette: state.palette) },
            policy: .after(timeline.reloadDate)
        ))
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
            palette: snapshot?.palette ?? .sundown
        )
    }
}
