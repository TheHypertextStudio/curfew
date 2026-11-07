@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment time-goal storage")
struct CommitmentTimeGoalStoreTests {
    private func makeGoal(id: UUID, revision: Int, title: String) throws -> CommitmentTimeGoal {
        try CommitmentTimeGoal(
            id: id, revision: revision, title: title,
            schedule: CommitmentSchedule(
                weekdays: [.monday], startMinute: 0, endMinute: 0, timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000, limit: .minimum,
            filter: .init(categoryID: "example"), restrictWhenUnavailable: true
        )
    }

    @Test("Drafts survive a new store and stale edits cannot replace newer revisions")
    func persistsAndRejectsStaleEdits() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("commitments.json")
        let first = CommitmentTimeGoalStore(url: url)
        let second = CommitmentTimeGoalStore(url: url)
        let id = UUID()
        let initial = try makeGoal(id: id, revision: 1, title: "First")
        try first.save(initial, expectedRevision: nil)
        #expect(try second.load() == [initial])
        let edited = try makeGoal(id: id, revision: 2, title: "Updated")
        try second.save(edited, expectedRevision: 1)
        #expect(throws: CommitmentTimeGoalStore.StoreError.conflict) {
            try first.save(edited, expectedRevision: 1)
        }
        #expect(try first.load() == [edited])
        #expect(throws: CommitmentTimeGoalStore.StoreError.conflict) {
            try first.remove(id: id, expectedRevision: 1)
        }
        try first.remove(id: id, expectedRevision: 2)
        #expect(try second.load().isEmpty)
    }

    @Test("Corrupt data is surfaced rather than replaced with an empty list")
    func corruptData() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("commitments.json")
        try Data("not json".utf8).write(to: url)
        let store = CommitmentTimeGoalStore(url: url)
        #expect(throws: (any Error).self) { try store.load() }
        #expect(throws: (any Error).self) {
            try store.save(makeGoal(id: UUID(), revision: 1, title: "New"), expectedRevision: nil)
        }
        #expect(try Data(contentsOf: url) == Data("not json".utf8))
    }
}
