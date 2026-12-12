@testable import CurfewKit
import Foundation
import Testing

// swiftlint:disable file_length

@Suite("Commitment time-goal refresh")
@MainActor
// swiftlint:disable:next type_body_length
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

    @Test("Only the configured verifier can prepare a fresh result for an activated window")
    // swiftlint:disable:next function_body_length
    func preparesBoundResult() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let configuredGoal = try goal(id: UUID(), revision: 1)
        try store.save(configuredGoal, expectedRevision: nil)
        let goal = configuredGoal
        let window = try #require(goal.schedule.occurrence(containing: now))
        let verifier = UUID()
        let active = try occurrences.activate(
            goalID: goal.id, revision: goal.revision, startsAt: window.startsAt,
            endsAt: window.endsAt, verifierDeviceID: verifier
        )
        let service = CommitmentTimeGoalService(
            store: store,
            reader: .init { _ in try result() },
            now: { now }
        )
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.prepareResult(
                occurrenceID: active.occurrenceID, writerDeviceID: verifier,
                occurrences: occurrences
            )
        }
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.prepareResult(
                occurrenceID: active.occurrenceID,
                writerDeviceID: UUID(),
                occurrences: occurrences
            )
        }
        let prepared = try await service.prepareResult(
            occurrenceID: active.occurrenceID, writerDeviceID: verifier, occurrences: occurrences
        )
        #expect(prepared.occurrenceID == active.occurrenceID)
        #expect(prepared.conditionID == active.conditionID)
        #expect(prepared.revision == goal.revision)
        #expect(prepared.status == .satisfied)
        #expect(prepared.observedAt == now)
        #expect(prepared.expiresAt == now.addingTimeInterval(3600))
        try store.save(self.goal(id: goal.id, revision: 2), expectedRevision: 1)
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.prepareResult(
                occurrenceID: active.occurrenceID,
                writerDeviceID: verifier,
                occurrences: occurrences
            )
        }
    }

    @Test("A failed Docket check prepares an occurrence-bound unavailable result")
    // swiftlint:disable:next function_body_length
    func preparesUnavailableResult() async throws {
        enum Failure: Error { case offline }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let goal = try goal(id: UUID(), revision: 1)
        try store.save(goal, expectedRevision: nil)
        let window = try #require(goal.schedule.occurrence(containing: now))
        let writer = UUID()
        let occurrence = try occurrences.activate(
            goalID: goal.id, revision: goal.revision, startsAt: window.startsAt,
            endsAt: window.endsAt, verifierDeviceID: writer
        )
        try occurrences.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        let service = CommitmentTimeGoalService(
            store: store, reader: .init { _ in throw Failure.offline }, now: { now }
        )
        let prepared = try await service.prepareResult(
            occurrenceID: occurrence.occurrenceID, writerDeviceID: writer, occurrences: occurrences
        )
        #expect(prepared.status == .unavailable)
        #expect(prepared.observedAt == now)
        #expect(prepared.expiresAt <= window.endsAt)
        #expect(prepared.occurrenceID == occurrence.occurrenceID)
        #expect(prepared.conditionID == occurrence.conditionID)
        #expect(prepared.revision == goal.revision)
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"), writerDeviceID: writer
        )
        _ = try service.enqueueResult(
            prepared, writerDeviceID: writer, occurrences: occurrences, outbox: outbox
        ) { value, _, _ in
            #expect(value.status == .unavailable)
            return Data("encrypted".utf8)
        }
        #expect(try outbox.pending().count == 1)
        let cancelled = CommitmentTimeGoalService(
            store: store, reader: .init { _ in throw CancellationError() }, now: { now }
        )
        await #expect(throws: CancellationError.self) {
            try await cancelled.prepareResult(
                occurrenceID: occurrence.occurrenceID, writerDeviceID: writer,
                occurrences: occurrences
            )
        }
        let withdrawn = CommitmentTimeGoalService(
            store: store, reader: .init { _ in
                try occurrences.setVerificationAuthorized(
                    false,
                    occurrenceID: occurrence.occurrenceID
                )
                throw Failure.offline
            }, now: { now }
        )
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await withdrawn.prepareResult(
                occurrenceID: occurrence.occurrenceID, writerDeviceID: writer,
                occurrences: occurrences
            )
        }
    }

    @Test("An edit while Docket responds prevents preparing a result")
    func editDuringResultPreparation() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let initial = try goal(id: UUID(), revision: 1)
        try store.save(initial, expectedRevision: nil)
        let window = try #require(initial.schedule.occurrence(containing: now))
        let writer = UUID()
        let active = try occurrences.activate(
            goalID: initial.id, revision: 1, startsAt: window.startsAt, endsAt: window.endsAt,
            verifierDeviceID: writer
        )
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        let reader = CommitmentTimeGoalReader { _ in
            try store.save(goal(id: initial.id, revision: 2), expectedRevision: 1)
            return try result()
        }
        let service = CommitmentTimeGoalService(store: store, reader: reader, now: { now })
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.prepareResult(
                occurrenceID: active.occurrenceID,
                writerDeviceID: writer,
                occurrences: occurrences
            )
        }
    }

    @Test("Withdrawing authorization during a Docket check prevents preparing a result")
    func withdrawDuringResultPreparation() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let goal = try goal(id: UUID(), revision: 1)
        try store.save(goal, expectedRevision: nil)
        let window = try #require(goal.schedule.occurrence(containing: now))
        let writer = UUID()
        let active = try occurrences.activate(
            goalID: goal.id, revision: 1, startsAt: window.startsAt, endsAt: window.endsAt,
            verifierDeviceID: writer
        )
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        let reader = CommitmentTimeGoalReader { _ in
            try occurrences.setVerificationAuthorized(false, occurrenceID: active.occurrenceID)
            return try result()
        }
        let service = CommitmentTimeGoalService(store: store, reader: reader, now: { now })
        await #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try await service.prepareResult(
                occurrenceID: active.occurrenceID, writerDeviceID: writer, occurrences: occurrences
            )
        }
    }

    @Test("Queueing rechecks the occurrence, writer, and saved revision before sealing")
    // swiftlint:disable:next function_body_length
    func queuesOnlyCurrentResult() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let initial = try goal(id: UUID(), revision: 1)
        try store.save(initial, expectedRevision: nil)
        let window = try #require(initial.schedule.occurrence(containing: now))
        let writer = UUID()
        let active = try occurrences.activate(
            goalID: initial.id, revision: 1, startsAt: window.startsAt, endsAt: window.endsAt,
            verifierDeviceID: writer
        )
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        let service = CommitmentTimeGoalService(
            store: store,
            reader: .init { _ in try result() },
            now: { now }
        )
        let prepared = try await service.prepareResult(
            occurrenceID: active.occurrenceID,
            writerDeviceID: writer,
            occurrences: occurrences
        )
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"),
            writerDeviceID: writer
        )
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueResult(
                prepared,
                writerDeviceID: UUID(),
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _ in Data("bad".utf8) }
        }
        try occurrences.setVerificationAuthorized(false, occurrenceID: active.occurrenceID)
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueResult(
                prepared, writerDeviceID: writer, occurrences: occurrences, outbox: outbox
            ) { _, _, _ in Data("unauthorized".utf8) }
        }
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        let entry = try service.enqueueResult(
            prepared,
            writerDeviceID: writer,
            occurrences: occurrences,
            outbox: outbox
        ) { result, counter, version in
            #expect(result.occurrenceID == active.occurrenceID)
            #expect(counter == 1)
            #expect(version == 1)
            return Data("encrypted".utf8)
        }
        #expect(try outbox.pending() == [entry])
        #expect(throws: EncryptedRecordOutbox.OutboxError.pendingRecord) {
            try service.enqueueResult(
                prepared, writerDeviceID: writer, occurrences: occurrences, outbox: outbox
            ) { _, _, _ in
                Issue.record("A pending result must not be replaced")
                return Data("replacement".utf8)
            }
        }
        #expect(try outbox.pending() == [entry])
        try outbox.acknowledge(entry)
        let next = try service.enqueueResult(
            prepared, writerDeviceID: writer, occurrences: occurrences, outbox: outbox
        ) { _, counter, version in
            #expect(counter == 2)
            #expect(version == 2)
            return Data("next".utf8)
        }
        #expect(try outbox.pending() == [next])
        try store.save(goal(id: initial.id, revision: 2), expectedRevision: 1)
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueResult(
                prepared,
                writerDeviceID: writer,
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _ in Data("stale".utf8) }
        }
        #expect(try outbox.pending() == [next])
    }

    @Test("A device offer can only be queued for an authorized current occurrence")
    // swiftlint:disable:next function_body_length
    func queuesDeviceOffer() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let initial = try goal(id: UUID(), revision: 1)
        try store.save(initial, expectedRevision: nil)
        let window = try #require(initial.schedule.occurrence(containing: now))
        let writer = UUID()
        let target = UUID()
        let active = try occurrences.activate(
            goalID: initial.id,
            revision: 1,
            startsAt: window.startsAt,
            endsAt: window.endsAt,
            verifierDeviceID: writer
        )
        let service = CommitmentTimeGoalService(
            store: store,
            reader: .init { _ in try result() },
            now: { now }
        )
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"),
            writerDeviceID: writer
        )
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueDeviceOffer(
                occurrenceID: active.occurrenceID,
                writerDeviceID: writer,
                targets: [target],
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _, _, _ in Data("bad".utf8) }
        }
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        let entry = try service.enqueueDeviceOffer(
            occurrenceID: active.occurrenceID,
            writerDeviceID: writer,
            targets: [target],
            occurrences: occurrences,
            outbox: outbox
        ) { goal, occurrence, devices, counter, version in
            #expect(goal == initial)
            #expect(occurrence.occurrenceID == active.occurrenceID)
            #expect(devices == [target])
            #expect(counter == 1 && version == 1)
            return Data("offer".utf8)
        }
        #expect(entry.recordID == active.occurrenceID)
        #expect(throws: EncryptedRecordOutbox.OutboxError.invalidData) {
            try service.enqueueDeviceOffer(
                occurrenceID: active.occurrenceID,
                writerDeviceID: writer,
                targets: [UUID()],
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _, _, _ in Data("changed".utf8) }
        }
        try store.save(goal(id: initial.id, revision: 2), expectedRevision: 1)
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueDeviceOffer(
                occurrenceID: active.occurrenceID,
                writerDeviceID: writer,
                targets: [target],
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _, _, _ in Data("stale".utf8) }
        }
    }

    @Test("An observation that ages out before signing is not queued")
    func refusesAgedResult() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentTimeGoalStore(url: directory.appendingPathComponent("goals.json"))
        let occurrences = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let initial = try goal(id: UUID(), revision: 1)
        try store.save(initial, expectedRevision: nil)
        let window = try #require(initial.schedule.occurrence(containing: now))
        let writer = UUID()
        let active = try occurrences.activate(
            goalID: initial.id, revision: 1, startsAt: window.startsAt, endsAt: window.endsAt,
            verifierDeviceID: writer
        )
        try occurrences.setVerificationAuthorized(true, occurrenceID: active.occurrenceID)
        var clock = now
        let service = CommitmentTimeGoalService(
            store: store,
            reader: .init { _ in try result() },
            now: { clock }
        )
        let prepared = try await service.prepareResult(
            occurrenceID: active.occurrenceID,
            writerDeviceID: writer,
            occurrences: occurrences
        )
        clock = now.addingTimeInterval(61)
        let outbox = EncryptedRecordOutbox(
            url: directory.appendingPathComponent("outbox.json"),
            writerDeviceID: writer
        )
        #expect(throws: CommitmentTimeGoalService.ServiceError.changed) {
            try service.enqueueResult(
                prepared,
                writerDeviceID: writer,
                occurrences: occurrences,
                outbox: outbox
            ) { _, _, _ in
                Issue.record("A stale result must not be sealed")
                return Data("unexpected".utf8)
            }
        }
        #expect(try outbox.pending().isEmpty)
    }
}
