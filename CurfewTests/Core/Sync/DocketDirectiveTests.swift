@testable import Curfew
import Foundation
import Testing

struct DocketDirectiveTests {
    @Test("Decodes directive/1 with holding and open day_start gates")
    func decodeDirective() throws {
        let holdingJSON = Data(#"""
        {
          "schemaVersion": "directive/1",
          "directiveId": "dir-1",
          "date": "2027-01-01",
          "timezone": "America/Los_Angeles",
          "generatedAt": "2027-01-01T15:00:00.000Z",
          "agendaReadiness": "ready",
          "plan": [
            {
              "taskId": "task-1",
              "calendarItemId": "cal-1",
              "organizationId": "org-1",
              "title": "Finish daily plan",
              "status": "planned",
              "startsAt": "2027-01-01T16:00:00.000Z",
              "endsAt": "2027-01-01T17:00:00.000Z",
              "url": "https://app.clearthedocket.com/tasks/task-1"
            }
          ],
          "posture": "on_track",
          "reason": "1 block left today.",
          "gates": [
            {
              "kind": "day_start",
              "state": "holding",
              "outstandingSteps": ["agenda_reviewed"],
              "releasedAt": null
            },
            {
              "kind": "day_end",
              "state": "holding",
              "outstandingSteps": ["day_reconciled"],
              "releasedAt": null
            }
          ],
          "checkInsDue": 0
        }
        """#.utf8)

        let directive = try DocketMCPWire.decodeDirective(holdingJSON)
        #expect(directive.directiveId == "dir-1")
        #expect(directive.dayStartGate?.state == "holding")
        #expect(!directive.isDayStartOpen)
        #expect(directive.plan.first?.title == "Finish daily plan")
    }

    @Test("Rejects unsupported directive schema versions")
    func rejectsUnknownSchemaVersion() {
        let badJSON = Data(#"""
        {
          "schemaVersion": "directive/99",
          "directiveId": "dir-1",
          "date": "2027-01-01",
          "gates": []
        }
        """#.utf8)
        #expect(throws: DocketClientError.self) {
            _ = try DocketMCPWire.decodeDirective(badJSON)
        }
    }

    @Test("Encodes acknowledge_directive arguments cleanly")
    func encodesAcknowledgment() throws {
        let ack = DocketDirectiveAcknowledgment(
            directiveId: "dir-42",
            appliedPosture: "on_track",
            enforced: true,
            note: "Sunrise gate completed."
        )
        let data = try JSONEncoder().encode(ack)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["directiveId"] as? String == "dir-42")
        #expect(object["appliedPosture"] as? String == "on_track")
        #expect(object["enforced"] as? Bool == true)
        #expect(object["note"] as? String == "Sunrise gate completed.")
    }
}
