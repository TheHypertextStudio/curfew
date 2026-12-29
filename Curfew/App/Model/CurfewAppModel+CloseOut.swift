import CurfewKit
import Foundation

/// The evening close-out's one addition: whether the morning's one thing was
/// done, asked on the lock and stored against that day.
@MainActor
extension CurfewAppModel {
    /// Unified anchor date for the evening close-out, shared by the prompt
    /// lookup, reflection timestamp, and one-thing outcome write so they always
    /// resolve to the same working day — even after midnight or at Sunrise.
    var eveningAnchorDate: Date {
        reflectionState.eveningLockDate
            ?? reflectionState.scheduledInterval?.start
            ?? state.lockDate
            ?? currentTime
    }

    /// The morning's one thing (and any already-ticked outcome) for the day
    /// the lock ended, or nil.
    var eveningOneThingStatus: (text: String, done: Bool?)? {
        let lock = eveningAnchorDate
        let calendar = Calendar.current
        let journal = JournalCalendar(calendar: calendar)
        let workingDay = journal.workingDay(forEvening: lock)
        let records = journalDayRecords(
            in: lock.addingTimeInterval(-86400) ... lock,
            calendar: calendar
        )
        guard let record = records.first(where: {
                  calendar.isDate($0.day, inSameDayAs: workingDay)
              }),
              let text = record.oneThing?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else { return nil }
        return (text, record.oneThingDone)
    }

    /// The morning's one thing text for the day the lock ended, or nil.
    var eveningOneThing: String? {
        eveningOneThingStatus?.text
    }

    /// Saves the close-out: the yes or no first (anchored to the evening's
    /// working day), then the answers, or skips the questions when none were
    /// answered.
    func saveEveningCloseOut(answers: [ReflectionAnswer], closeOut: EveningCloseOut) {
        closeOut.record { recordOneThingOutcome(done: $0, at: eveningAnchorDate) }
        if answers.isEmpty {
            skipReflection(gate: .evening)
        } else {
            saveReflection(gate: .evening, answers: answers)
        }
    }
}
