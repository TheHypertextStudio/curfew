import CurfewKit
import Foundation
import WidgetKit

/// WidgetKit `TimelineProvider` that reads the settings and live state the
/// app mirrors into the App Group container and hands them to
/// ``CurfewWidgetTimeline``, which decides every entry and the reload time.
struct CurfewWidgetProvider: TimelineProvider {
    /// Returns the safe placeholder entry rendered in the widget
    /// gallery and during data-loading transitions.
    func placeholder(in _: Context) -> CurfewWidgetEntry {
        .placeholder
    }

    /// Single-shot snapshot for the widget picker preview. Reads live
    /// settings so the gallery mirrors the user's real schedule.
    func getSnapshot(in _: Context, completion: @escaping (CurfewWidgetEntry) -> Void) {
        let now = Date()
        let timeline = timeline(at: now)
        completion(timeline.moment(at: now).map(CurfewWidgetEntry.init) ?? .placeholder)
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<CurfewWidgetEntry>) -> Void) {
        let timeline = timeline(at: Date())
        completion(Timeline(
            entries: timeline.moments.map(CurfewWidgetEntry.init),
            policy: .after(timeline.reloadDate)
        ))
    }

    private func timeline(at now: Date) -> CurfewWidgetTimeline {
        let store = WidgetSharedStateStore()
        let settings = store.loadSettings()
        let live = store.loadEnforcement().map {
            CurfewWidgetLiveState(
                phase: $0.phase,
                minutesRemaining: $0.minutesRemaining,
                lockDate: $0.lockDate,
                unlockDate: $0.unlockDate,
                updatedAt: $0.updatedAt
            )
        }
        return CurfewWidgetTimeline(
            now: now,
            schedule: settings.schedule,
            warningIntervals: settings.warningIntervals,
            live: live
        )
    }
}
