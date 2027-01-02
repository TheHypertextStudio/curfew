@testable import CurfewKit
import Foundation
import Testing

@Suite("Sunrise plan gate contract")
struct SunrisePlanGateTests {
    @Test("Decodes an open sunrise-gate/1 snapshot with items")
    func decodeOpenSnapshot() throws {
        let json = """
        {
          "schemaVersion": "sunrise-gate/1",
          "gateID": "day-2027-01-02",
          "providerName": "Morning Planner",
          "state": "open",
          "summary": "2 blocks scheduled.",
          "items": [
            { "title": "Ship standards update" },
            { "title": "Walk the dog" }
          ]
        }
        """
        let observed = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = try SunrisePlanGateSnapshot.decodeWire(
            Data(json.utf8),
            observedAt: observed
        )
        #expect(snapshot.gateID == "day-2027-01-02")
        #expect(snapshot.providerName == "Morning Planner")
        #expect(snapshot.isOpen)
        #expect(snapshot.summary == "2 blocks scheduled.")
        #expect(snapshot.items.map(\.title) == ["Ship standards update", "Walk the dog"])
        #expect(snapshot.actionURL == nil)
        #expect(snapshot.observedAt == observed)
    }

    @Test("Decodes a holding snapshot with an https action URL")
    func decodeHoldingSnapshotWithAction() throws {
        let json = """
        {
          "schemaVersion": "sunrise-gate/1",
          "gateID": "day-2027-01-02",
          "providerName": "Planner",
          "state": "holding",
          "summary": "No plan committed yet.",
          "actionTitle": "Open planner",
          "actionURL": "https://example.com/today"
        }
        """
        let snapshot = try SunrisePlanGateSnapshot.decodeWire(Data(json.utf8))
        #expect(!snapshot.isOpen)
        #expect(snapshot.actionTitle == "Open planner")
        #expect(snapshot.actionURL == URL(string: "https://example.com/today"))
    }

    @Test("Rejects unknown schema versions and non-http action URLs")
    func rejectsInvalidSnapshots() {
        let badVersion = """
        {
          "schemaVersion": "sunrise-gate/99",
          "gateID": "day-1",
          "providerName": "Planner",
          "state": "open"
        }
        """
        #expect(throws: SunrisePlanGateError.malformedSnapshot) {
            try SunrisePlanGateSnapshot.decodeWire(Data(badVersion.utf8))
        }

        let badScheme = """
        {
          "schemaVersion": "sunrise-gate/1",
          "gateID": "day-1",
          "providerName": "Planner",
          "state": "holding",
          "actionTitle": "Open",
          "actionURL": "file:///etc/passwd"
        }
        """
        #expect(throws: SunrisePlanGateError.malformedSnapshot) {
            try SunrisePlanGateSnapshot.decodeWire(Data(badScheme.utf8))
        }
    }

    @Test("Discovers sunrise-gate-plugin/1 manifests while ignoring work-block plugins")
    func discoverIgnoresOtherSchemas() throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("sunrise-gate-plugins-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let planDir = temp.appendingPathComponent("daily-planner", isDirectory: true)
        let blockDir = temp.appendingPathComponent("focus-hook", isDirectory: true)
        try FileManager.default.createDirectory(at: planDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: blockDir, withIntermediateDirectories: true)

        let planManifest = """
        {
          "schemaVersion": "sunrise-gate-plugin/1",
          "id": "daily-planner",
          "name": "Daily Planner",
          "command": "./gate.sh",
          "supportsAcknowledge": true
        }
        """
        let blockManifest = """
        {
          "schemaVersion": "work-block-plugin/1",
          "id": "focus-hook",
          "name": "Focus Hook",
          "kind": "script",
          "command": "./hook.sh"
        }
        """
        try Data(planManifest.utf8).write(to: planDir.appendingPathComponent("plugin.json"))
        try Data(blockManifest.utf8).write(to: blockDir.appendingPathComponent("plugin.json"))

        let discovered = SunrisePlanGateManifest.discover(in: temp)
        #expect(discovered.count == 1)
        #expect(discovered.first?.id == "daily-planner")
        #expect(discovered.first?.supportsAcknowledge == true)
    }
}
