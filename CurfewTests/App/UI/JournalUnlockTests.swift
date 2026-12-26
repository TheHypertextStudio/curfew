@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Early unlocks from other devices, in the Journal's own rows.
@MainActor
extension JournalPresentationTests {
    @Test("Unlocks from other devices join the day's reasons and leave its stop time alone")
    func unlocksFromOtherDevices() throws {
        let recorded = day(2026, 11, 11)
        let elsewhere = day(2026, 11, 13)
        let curfew = at(recorded, 18)
        let screen = JournalScreen(
            records: [JournalDayRecord(
                day: recorded,
                ending: DayEnding(cause: .lock, stoppedAt: curfew, scheduledCurfew: curfew),
                overrideCount: 1, overrideMinutes: 30, overrideReasons: ["Here."]
            )],
            unlocks: [
                unlock(.lock, "On the other Mac.", at(recorded, 20), minutes: 15),
                unlock(.lock, "Shut down twice.", at(recorded, 21), label: "Emergency release"),
                unlock(.workBlock, "Done early.", at(recorded, 11), label: "Writing"),
                unlock(.alarm, "Already up.", at(elsewhere, 7)),
                unlock(.lock, "Last month.", at(day(2026, 10, 1), 20), minutes: 15)
            ],
            period: .containing(recorded, range: .week, calendar: calendar),
            today: day(2026, 11, 14),
            workingWeekdays: weekdays,
            format: format
        )

        #expect(screen.rows.map(\.day) == [elsewhere, recorded])
        let here = try #require(screen.rows.last)
        #expect(here.offset == 30)
        #expect(here.details.filter { $0.value.hasPrefix("“") } == [
            JournalDetail(term: "Your reason", value: "“Here.”"),
            JournalDetail(term: "Writing", value: "“Done early.”"),
            JournalDetail(term: "Your reason", value: "“On the other Mac.”"),
            JournalDetail(term: "Emergency release", value: "“Shut down twice.”")
        ])
        #expect(screen.rows.first?.details.last == JournalDetail(
            term: "Alarm", value: "“Already up.”"
        ))
        let words = try #require(screen.words.overrides.first)
        #expect(screen.words.overrides.count == 1)
        #expect(words.title.contains("2 overrides"))
        #expect(words.reasons == ["Here.", "On the other Mac."])
    }

    private func unlock(
        _ kind: EarlyUnlock.Kind, _ reason: String, _ date: Date,
        minutes: Int? = nil, label: String? = nil
    ) -> EarlyUnlock {
        EarlyUnlock(
            id: UUID(), kind: kind, reason: reason, startsAt: date,
            durationMinutes: minutes, label: label
        )
    }
}
