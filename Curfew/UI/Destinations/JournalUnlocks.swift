import CurfewKit
import Foundation

/// Early unlocks from the account, in the rows the Journal already has.
enum JournalUnlocks {
    /// The unlocks of `period` by working day, oldest first.
    static func byDay(
        _ unlocks: [EarlyUnlock], in period: JournalPeriod, calendar: Calendar
    ) -> [Date: [EarlyUnlock]] {
        let journal = JournalCalendar(calendar: calendar)
        return Dictionary(grouping: unlocks.sorted { $0.startsAt < $1.startsAt }) {
            journal.workingDay(forEvening: $0.startsAt)
        }
        .filter { period.interval.start <= $0.key && $0.key < period.interval.end }
    }

    static func detail(_ unlock: EarlyUnlock) -> JournalDetail {
        let term = switch unlock.kind {
        case .lock: unlock.label ?? "Your reason"
        case .workBlock: unlock.label ?? "Work block"
        case .alarm: unlock.label ?? "Alarm"
        }
        return JournalDetail(term: term, value: "“\(unlock.reason)”")
    }
}
