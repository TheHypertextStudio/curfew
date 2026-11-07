@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment time-goal refresh")
@MainActor
struct CommitmentTimeGoalServiceTests {
    private let now = ISO8601DateFormatter().date(from: "2026-11-02T16:00:00Z")!

    private func goal(id: UUID, revision: Int) throws -> CommitmentTimeGoal {
        try CommitmentTimeGoal(
            id: id, revision: revision, title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday], startMinute: 0, endMinute: 0, timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000, limit: .minimum,
            filter: .init(categoryID: "category-1"), restrictWhenUnavailable: true
        )
    }

    private func result() throws -> DocketTimeGoalProgress {
        let data = try JSONSerialization.data(withJSONObject: [
            "elapsedMs": 7_200_000, "targetMs": 7_200_000, "satisfied": true,
            "observedAt": "2026-11-02T16:00:00Z"
        ])
        return try DocketTimeGoalProgress.decode(data, targetMilliseconds: 7_200_000, now: now)
    }

    @Test("A saved goal can use a matching fresh result")
    func readsSavedGoal() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let goal = try goal(id: UUID(), revision: 1)
        try store.save(goal, expectedRevision: nil)
        let reader = CommitmentTimeGoalReader { _ in try result() }
        let service = CommitmentTimeGoalService(store: store, reader: reader, now: { now })
        let evaluation = try await service.refresh(id: goal.id)
        #expect(evaluation == .measured(elapsedMilliseconds: 7_200_000, shouldRestrict: false))
    }

    @Test("An edit during a request invalidates the old response")
    func editDuringRequest() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let initial = try goal(id: UUID(), revision: 1)
        try store.save(initial, expectedRevision: nil)
        let reader = CommitmentTimeGoalReader { _ in
            try store.save(goal(id: initial.id, revision: 2), expectedRevision: 1)
            return try result()
        }
        let service = CommitmentTimeGoalService(store: store, reader: reader, now: { now })
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.refresh(id: initial.id)
        }
        #expect(try store.load().first?.revision == 2)
    }

    @Test("A connection failure remains an error")
    func connectionFailure() async throws {
        enum Failure: Error { case offline }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let goal = try goal(id: UUID(), revision: 1)
        try store.save(goal, expectedRevision: nil)
        let reader = CommitmentTimeGoalReader { _ in throw Failure.offline }
        let service = CommitmentTimeGoalService(store: store, reader: reader, now: { now })
        await #expect(throws: Failure.offline) { try await service.refresh(id: goal.id) }
    }
}
