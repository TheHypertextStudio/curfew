import Foundation
import WidgetKit

/// One moment of the widget's timeline: the phase, the time left, and the
/// two times the widget can name.
struct CurfewWidgetEntry: TimelineEntry {
    let date: Date
    /// `working`, `warning`, `locked` or `day_off`.
    let phase: String
    /// Whole minutes until curfew; never negative.
    let minutesRemaining: Int
    /// Today's curfew, or `nil` on a day off.
    let lockDate: Date?
    /// When this Mac unlocks, or `nil` on a day off.
    let unlockDate: Date?
    /// Length of the waking day the sun is measured against.
    let dayMinutes: Int

    init(_ moment: CurfewWidgetMoment) {
        self.date = moment.date
        self.phase = moment.phase
        self.minutesRemaining = moment.minutesRemaining
        self.lockDate = moment.lockDate
        self.unlockDate = moment.unlockDate
        self.dayMinutes = moment.dayMinutes
    }

    static var placeholder: CurfewWidgetEntry {
        let now = Date()
        return CurfewWidgetEntry(CurfewWidgetMoment(
            date: now,
            phase: "working",
            minutesRemaining: 150,
            lockDate: now.addingTimeInterval(150 * 60),
            unlockDate: nil,
            dayMinutes: CurfewWidgetPresentation.dayLengthMinutes
        ))
    }
}
