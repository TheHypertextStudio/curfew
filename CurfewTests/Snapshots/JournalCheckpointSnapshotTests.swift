#if DEBUG
    @testable import Curfew
    import CurfewKit
    import XCTest

    extension DestinationSnapshotTests {
        /// Answers that arrived from a phone read as part of the opened day.
        func testRendersPhoneCheckpointAnswers() throws {
            let calendar = Calendar.current
            let day = try XCTUnwrap(
                calendar.date(from: DateComponents(year: 2026, month: 12, day: 16))
            )
            let askedAt = try XCTUnwrap(calendar.date(byAdding: .minute, value: 905, to: day))
            let screen = JournalScreen(
                records: [JournalDayRecord(
                    day: day,
                    oneThing: "Send the release notes to the team",
                    oneThingDone: true,
                    readiness: JournalRating(value: 4, scale: 5)
                )],
                checkpoints: [SyncedCheckpointEntry(
                    id: UUID(), checkpointName: "Afternoon check", askedAt: askedAt,
                    answers: [
                        .init(prompt: "How is your energy?", text: "3 of 5"),
                        .init(prompt: "Did you take a break?", text: "Yes"),
                        .init(prompt: "What is left today?", text: "Two reviews and a call.")
                    ]
                )],
                period: JournalPeriod.containing(day, range: .week, calendar: calendar),
                today: day.addingTimeInterval(86400),
                workingWeekdays: [.monday, .tuesday, .wednesday, .thursday, .friday],
                format: JournalFormat(calendar: calendar)
            )
            try renderJournalPage(screen, named: "journal-phone-checkpoint-light", height: 1500)
        }
    }
#endif
