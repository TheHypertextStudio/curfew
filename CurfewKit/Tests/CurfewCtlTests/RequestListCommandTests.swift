@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct RequestListCommandTests {
    private func requests() -> [MCPPendingRequest] {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let pending = MCPPendingRequest(
            tool: .requestExtension, argumentsJSON: "{}", requestedAt: base
        )
        var denied = MCPPendingRequest(
            tool: .setSchedule, argumentsJSON: "{}", requestedAt: base.addingTimeInterval(60)
        )
        denied.status = .denied
        denied.resolvedAt = base.addingTimeInterval(90)
        denied.denialReason = "Not during lockout"
        return [pending, denied]
    }

    @Test("Request list shows every record newest first with its decision")
    func listsNewestFirst() throws {
        let records = requests()
        let object = try RequestListCommand.parse([]).object(requests: records)
        let listed = try #require(object["requests"] as? [[String: Any]])
        #expect(listed.map { $0["request_id"] as? String } == [
            records[1].id.uuidString, records[0].id.uuidString
        ])
        #expect(listed.first?["status"] as? String == "denied")
        #expect(listed.first?["tool"] as? String == "curfew.set_schedule")
        #expect(listed.first?["denial_reason"] as? String == "Not during lockout")
        #expect(listed.first?["resolved_at"] is String)
        #expect(listed.last?["requested_at"] as? String == "2027-01-15T08:00:00Z")
    }

    @Test("Request list filters by status and rejects unknown statuses")
    func filtersByStatus() throws {
        let object = try RequestListCommand.parse(["--status", "pending"])
            .object(requests: requests())
        let listed = try #require(object["requests"] as? [[String: Any]])
        #expect(listed.count == 1)
        #expect(listed.first?["status"] as? String == "pending")
        #expect(throws: (any Error).self) {
            _ = try RequestListCommand.parse(["--status", "maybe"])
        }
    }

    @Test("Plain request list names each request and says when there are none")
    func plainOutput() throws {
        let command = try RequestListCommand.parse([])
        #expect(command.formatPlain(requests: []) == "No approval requests.")
        let text = command.formatPlain(requests: requests())
        #expect(text.contains("denied"))
        #expect(text.contains("Not during lockout"))
        #expect(text.contains("curfew.request_extension"))
    }
}
