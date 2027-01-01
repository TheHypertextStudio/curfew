@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

/// Early unlocks from other devices, next to this Mac's own activity.
struct EarlyUnlockActivityTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Early unlocks are listed by time among this Mac's events")
    func plainList() throws {
        let text = try ActivityCommand.formatPlain(
            events: [event(at: start), event(at: start + 7200)],
            unlocks: unlocks(in: start ... start + 7200),
            includeDates: false
        )
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 4)
        #expect(lines[1].hasSuffix("Emergency release. Reason: It shut down twice."))
        #expect(lines[2].hasSuffix(
            "Work block ended early on another device: Writing. Reason: Done early."
        ))
    }

    @Test("JSON keeps early unlocks apart from events, with their origin")
    func json() throws {
        let data = try ActivityCommand.jsonData(
            events: [event(at: start)], unlocks: unlocks(in: start ... start + 7200)
        )
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["events"] as? [Any])?.count == 1)
        let early = try #require(object["early_unlocks"] as? [[String: Any]])
        #expect(early.map { $0["origin"] as? String } == ["another_device", "this_mac"])
        #expect(early.map { $0["kind"] as? String } == ["work_block", "lock"])
        #expect(early.first?["reason"] as? String == "Done early.")
    }

    @Test("Only the asked-for days are read, and a missing file means none")
    func range() throws {
        #expect(try unlocks(in: start - 200 ... start - 100).isEmpty)
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID()).json")
        #expect(try SyncedUnlockLog.unlocks(in: start ... start + 1, at: missing).isEmpty)
    }

    private func event(at date: Date) -> ActivityEvent {
        ActivityEvent(
            timestamp: date, gateKind: GateKind.curfew, kind: .lockoutStarted,
            minutesValue: nil, note: nil
        )
    }

    /// Reads the file the way the app writes it. `UnlockHistoryTests` checks
    /// that what the app writes can be read here.
    private func unlocks(in range: ClosedRange<Date>) throws -> [SyncedUnlock] {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("synced-unlocks-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let first = (start + 600).timeIntervalSinceReferenceDate
        let second = (start + 3600).timeIntervalSinceReferenceDate
        try Data("""
        [
            {"recordedHere": true, "unlock": {
                "id": "\(UUID())", "kind": "lock", "label": "Emergency release",
                "reason": "It shut down twice.", "startsAt": \(second),
                "authorizedBy": "device", "targetDeviceIDs": []
            }},
            {"recordedHere": false, "unlock": {
                "id": "\(UUID())", "kind": "work_block", "label": "Writing",
                "reason": "Done early.", "startsAt": \(first),
                "authorizedBy": "device", "targetDeviceIDs": ["\(UUID())"]
            }}
        ]
        """.utf8).write(to: url)
        return try SyncedUnlockLog.unlocks(in: range, at: url)
    }
}
