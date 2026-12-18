@testable import curfew_ctl
@testable import CurfewKit
import Foundation
import Testing

struct JournalCommandTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date {
        calendar.date(from: DateComponents(
            year: 2027, month: 1, day: day, hour: hour, minute: minute
        ))!
    }

    private struct Logs {
        let directory: URL
        let activity: ActivityStore
        let reflections: ReflectionStore
        let overrides: [OverrideEvent]
    }

    private func withLogs(_ body: (Logs) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("journal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let activity = try ActivityStore(directory: directory)
        let reflections = try ReflectionStore(directory: directory)
        try reflections.append(Reflection(timestamp: at(9), gate: .morning, answers: [
            ReflectionAnswer(
                promptID: JournalPromptIDs.oneThing,
                promptTextSnapshot: "What is today for?",
                value: .text("Ship billing")
            ),
            ReflectionAnswer(
                promptID: JournalPromptIDs.readiness,
                promptTextSnapshot: "How ready do you feel?",
                value: .rating(value: 4, scale: 5)
            )
        ]))
        try activity.append(ActivityEvent(
            timestamp: at(17), gateKind: GateKind.curfew, kind: .extensionGranted,
            minutesValue: 15, note: nil
        ))
        try activity.append(DayEnding(
            cause: .calledItADay, stoppedAt: at(17, 40), scheduledCurfew: at(18)
        ).activityEvent())
        try activity.append(OneThingOutcome.event(done: true, at: at(17, 45)))
        let override = OverrideEvent(
            timestamp: at(18, 30, day: 14), deviceName: "Mac",
            reason: "Production incident needed a fix before tomorrow morning's launch.",
            grantedDurationMinutes: 30
        )
        try body(Logs(
            directory: directory, activity: activity, reflections: reflections,
            overrides: [override]
        ))
    }

    private func records(_ logs: Logs) throws -> [JournalDayRecord] {
        try JournalLog.records(
            in: at(0, day: 14) ... at(23, day: 15),
            activity: logs.activity,
            reflections: logs.reflections,
            overrides: logs.overrides,
            calendar: calendar
        )
    }

    @Test("Journal records combine the activity, reflection, and override logs per day")
    func recordsMatchTheApp() throws {
        try withLogs { logs in
            let days = try records(logs)
            #expect(days.map(\.day) == [at(0, day: 14), at(0, day: 15)])
            let today = try #require(days.last)
            #expect(today.oneThing == "Ship billing")
            #expect(today.oneThingDone == true)
            #expect(today.ending?.cause == .calledItADay)
            #expect(today.extensionMinutes == 15)
            #expect(days.first?.overrideMinutes == 30)
        }
    }

    @Test("Journal JSON reports each day with durations in seconds")
    func journalJSON() throws {
        try withLogs { logs in
            let object = try JournalOutput.object(records(logs), calendar: calendar)
            let days = try #require(object["days"] as? [[String: Any]])
            let today = try #require(days.last)
            #expect(today["date"] as? String == "2027-01-15")
            #expect(today["outcome"] as? String == "stopped_before_curfew")
            #expect(today["stop_offset_seconds"] as? Int == -1200)
            #expect(today["extension_seconds"] as? Int == 900)
            #expect(today["one_thing"] as? [String: AnyHashable] == [
                "text": "Ship billing", "done": true
            ])
            #expect(today["readiness"] as? [String: Int] == ["value": 4, "scale": 5])
            let ending = try #require(today["ending"] as? [String: Any])
            #expect(ending["cause"] as? String == "called_it_a_day")
            #expect(ending["stopped_at"] as? String == "2027-01-15T17:40:00Z")
            #expect(ending["scheduled_curfew"] as? String == "2027-01-15T18:00:00Z")
            #expect(days.first?["override_seconds"] as? Int == 1800)
        }
    }

    @Test("Journal CSV has one row per day with a stable header")
    func journalCSV() throws {
        try withLogs { logs in
            let rows = try JournalOutput.csv(records(logs), calendar: calendar)
                .components(separatedBy: "\r\n")
            #expect(rows.first == JournalOutput.csvHeader)
            #expect(rows.count == 3)
            #expect(rows.last?.hasPrefix(
                "2027-01-15,called_it_a_day,2027-01-15T17:40:00Z,2027-01-15T18:00:00Z,-20,1,15,0,0,"
            ) == true)
            #expect(rows.last?.contains("\"Ship billing\",true,4/5,") == true)
        }
    }

    @Test("Plain journal output names the stop, the one thing, and the extra time")
    func journalPlain() throws {
        try withLogs { logs in
            let text = try JournalOutput.plain(records(logs), calendar: calendar)
            #expect(text.contains("One thing: Ship billing (done)"))
            #expect(text.contains("Stopped 20 min before curfew (called it a day)"))
            #expect(text.contains("Extra time: 1 extension (15 min)"))
            #expect(text.contains("Readiness: 4/5"))
            #expect(JournalOutput.plain([], calendar: calendar) == "No journal days in this range.")
        }
    }

    @Test("Journal export writes a new file and never replaces an existing one")
    func exportWritesFile() throws {
        try withLogs { logs in
            let url = logs.directory.appendingPathComponent("journal.csv")
            let command = try JournalExportCommand.parse([
                "--format", "csv", "--output", url.path
            ])
            try command.write(records(logs), calendar: calendar)
            let saved = try String(contentsOf: url, encoding: .utf8)
            #expect(saved.hasPrefix(JournalOutput.csvHeader))
            #expect(throws: CLIError.self) {
                try command.write(records(logs), calendar: calendar)
            }
            #expect(throws: (any Error).self) {
                _ = try JournalExportCommand.parse(["--format", "xml"])
            }
            #expect(throws: (any Error).self) {
                _ = try JournalExportCommand.parse(["--days", "3", "--since", "2027-01-01"])
            }
        }
    }

    @Test("Journal ranges count today and accept a start date")
    func ranges() throws {
        let now = at(12)
        let week = try JournalShowCommand.parse([]).range(now: now, calendar: calendar)
        #expect(week.lowerBound == at(0, day: 9))
        let since = try JournalExportCommand.parse(["--since", "2027-01-01"])
            .range(now: now, calendar: calendar)
        #expect(since.lowerBound == at(0, day: 1))
        #expect(since.upperBound == now)
    }
}
