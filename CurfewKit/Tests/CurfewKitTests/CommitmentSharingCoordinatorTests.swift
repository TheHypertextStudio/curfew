@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment sharing")
@MainActor
struct CommitmentSharingCoordinatorTests {
    private let now = ISO8601DateFormatter().date(from: "2026-11-02T15:00:00Z")!

    @Test("An explicit share prepares the next occurrence once")
    // swiftlint:disable:next function_body_length
    func sharesNextOccurrence() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let goals = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let writer = UUID()
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"),
            writerDeviceID: writer
        )
        let goal = try CommitmentTimeGoal(
            id: UUID(),
            revision: 1,
            title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday],
                startMinute: 16 * 60,
                endMinute: 18 * 60,
                timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000,
            limit: .minimum,
            filter: .init(),
            restrictWhenUnavailable: true
        )
        try goals.save(goal, expectedRevision: nil)
        let coordinator = CommitmentSharingCoordinator(
            goals: goals,
            occurrences: occurrences,
            outbox: outbox,
            now: { now }
        )
        var calls = 0
        let first = try coordinator.share(goal: goal, writerDeviceID: writer) { occurrence in
            calls += 1
            #expect(occurrence.verificationAuthorized)
            #expect(occurrence.startsAt == now.addingTimeInterval(3600))
            _ = try outbox
                .enqueueVersioned(recordID: occurrence.occurrenceID, newRecordOnly: true) { _, _ in
                    Data("offer".utf8)
                }
        }
        #expect(first == .queued)
        #expect(try coordinator.share(goal: goal, writerDeviceID: writer) { _ in
            calls += 1
        } == .alreadyPrepared)
        #expect(calls == 1)
        #expect(try occurrences.load().count == 1)
        try outbox.acknowledge(#require(outbox.pending().first))
        #expect(try coordinator.share(goal: goal, writerDeviceID: writer) { _ in
            calls += 1
        } == .alreadyPrepared)
        #expect(calls == 1)
    }

    @Test("A failed share does not leave verification authorized")
    func failedShare() throws {
        enum Failure: Error { case unavailable }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let goals = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let writer = UUID()
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"),
            writerDeviceID: writer
        )
        let goal = try CommitmentTimeGoal(
            id: UUID(),
            revision: 1,
            title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday],
                startMinute: 0,
                endMinute: 0,
                timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 1,
            limit: .minimum,
            filter: .init(),
            restrictWhenUnavailable: true
        )
        try goals.save(goal, expectedRevision: nil)
        let coordinator = CommitmentSharingCoordinator(
            goals: goals,
            occurrences: occurrences,
            outbox: outbox,
            now: { now }
        )
        #expect(throws: Failure.unavailable) {
            try coordinator
                .share(goal: goal, writerDeviceID: writer) { _ in throw Failure.unavailable }
        }
        #expect(try occurrences.load().first?.verificationAuthorized == false)
    }
}
