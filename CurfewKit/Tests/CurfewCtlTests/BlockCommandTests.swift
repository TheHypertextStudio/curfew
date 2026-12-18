import ArgumentParser
@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct BlockCommandTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let profiles = [WorkBlockProfile(name: "Snorkel")]

    private func inbox() -> WorkBlockInbox {
        WorkBlockInbox(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("block-cli-\(UUID().uuidString)", isDirectory: true)
        )
    }

    @Test func startQueuesARequestForTheApp() throws {
        let inbox = inbox()
        let command = try BlockStartCommand.parse(["--profile", "snorkel", "--until", "+90m"])
        let output = try command.output(inbox: inbox, profiles: profiles, now: now, wait: 0)
        let queued = try #require(inbox.pending().first)
        #expect(queued.profile == "snorkel")
        #expect(queued.source == .cli)
        #expect(queued.until == now.addingTimeInterval(5400))
        #expect(output.contains("Curfew starts it"))
    }

    @Test func startReportsWhatTheAppDid() throws {
        let inbox = inbox()
        let command = try BlockStartCommand.parse([
            "--profile", "Snorkel", "--until", "2027-01-15T08:00:00Z", "--json"
        ])
        let until = try #require(ISO8601DateFormatter().date(from: "2027-01-15T08:00:00Z"))
        let answer = Thread {
            while inbox.pending().isEmpty { Thread.sleep(forTimeInterval: 0.02) }
            let request = inbox.pending()[0]
            inbox.complete(
                request.id,
                with: .success(.init(status: .extended, profile: "Snorkel", until: until))
            )
        }
        answer.start()
        let output = try command.output(
            inbox: inbox,
            profiles: profiles,
            now: until.addingTimeInterval(-3600),
            wait: 5
        )
        let object = try #require(JSONSerialization
            .jsonObject(with: Data(output.utf8)) as? [String: Any])
        #expect(object["block_status"] as? String == "extended")
        #expect(object["until"] as? String == "2027-01-15T08:00:00Z")
    }

    @Test func startRefusesARequestTheAppWouldRefuse() {
        let inbox = inbox()
        for arguments in [
            ["--profile", "Nope", "--until", "+30m"],
            ["--profile", "Snorkel", "--until", "+13h"],
            ["--profile", "Snorkel", "--until", "2020-01-01T00:00:00Z"]
        ] {
            #expect(throws: WorkBlockStartError.self) {
                try BlockStartCommand.parse(arguments).output(
                    inbox: inbox,
                    profiles: profiles,
                    now: now,
                    wait: 0
                )
            }
        }
        #expect(inbox.pending().isEmpty)
    }

    @Test func endIsRefusedAndPointsAtBreakGlass() throws {
        let command = try BlockEndCommand.parse([])
        let error = try #require(throws: CLIError.self) { try command.run() }
        #expect(error.code == "block.end_refused")
        #expect(error.exitStatus == 69)
        #expect(error.action?.contains("sudo curfew-ctl break-glass") == true)
        #expect(CLIError.explanations["block.end_refused"] != nil)
    }

    @Test func untilAcceptsATimeOfDayAndRelativeLengths() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let noon = try #require(calendar.date(from: DateComponents(
            year: 2027,
            month: 1,
            day: 15,
            hour: 12
        )))
        #expect(try BlockUntil.parse("+2h", now: noon, calendar: calendar) == noon
            .addingTimeInterval(7200))
        #expect(try BlockUntil.parse("17:30", now: noon, calendar: calendar)
            == calendar.date(from: DateComponents(
                year: 2027,
                month: 1,
                day: 15,
                hour: 17,
                minute: 30
            )))
        #expect(try BlockUntil.parse("09:00", now: noon, calendar: calendar)
            == calendar.date(from: DateComponents(year: 2027, month: 1, day: 16, hour: 9)))
        #expect(throws: ValidationError.self) { try BlockUntil.parse(
            "soon",
            now: noon,
            calendar: calendar
        ) }
    }
}
