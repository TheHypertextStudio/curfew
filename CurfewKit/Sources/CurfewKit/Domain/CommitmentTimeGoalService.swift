import Foundation

/// Checks a saved local goal without applying an obsolete asynchronous result.
@MainActor
public final class CommitmentTimeGoalService {
    public enum ServiceError: Error, Equatable, Sendable {
        case missing
        case changed
    }

    public enum ResultStatus: Equatable, Sendable {
        case pending, satisfied, unavailable
    }

    public struct PreparedResult: Equatable, Sendable {
        public let occurrenceID: UUID
        public let conditionID: UUID
        public let revision: Int
        public let status: ResultStatus
        public let observedAt: Date
        public let expiresAt: Date
    }

    private let store: CommitmentTimeGoalStore
    private let reader: CommitmentTimeGoalReader
    private let now: @MainActor () -> Date

    public init(
        store: CommitmentTimeGoalStore,
        reader: CommitmentTimeGoalReader,
        now: @escaping @MainActor () -> Date = Date.init
    ) {
        self.store = store
        self.reader = reader
        self.now = now
    }

    public func refresh(id: UUID) async throws -> CommitmentTimeGoal.Evaluation {
        guard let goal = try store.load().first(where: { $0.id == id }) else {
            throw ServiceError.missing
        }
        let observation = try await reader.read(goal, at: now())
        guard let latest = try store.load().first(where: { $0.id == id }), latest == goal else {
            throw ServiceError.changed
        }
        return latest.evaluate(at: now(), observation: observation)
    }

    /// Prepares a result for a reserved occurrence. A publisher must revalidate before signing.
    public func prepareResult(
        occurrenceID: UUID, writerDeviceID: UUID, occurrences: CommitmentOccurrenceStore
    ) async throws -> PreparedResult {
        guard let occurrence = try occurrences.load()
            .first(where: { $0.occurrenceID == occurrenceID })
        else { throw ServiceError.missing }
        guard occurrence.verificationAuthorized, occurrence.verifierDeviceID == writerDeviceID,
              let goal = try store.load().first(where: { $0.id == occurrence.goalID }),
              goal.revision == occurrence.revision,
              let window = goal.schedule.occurrence(containing: now()),
              window.startsAt == occurrence.startsAt, window.endsAt == occurrence.endsAt
        else { throw ServiceError.changed }
        let observation: CommitmentTimeGoal.Observation?
        do {
            observation = try await reader.read(goal, at: now())
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            observation = nil
        }
        try Task.checkCancellation()
        let checkedAt = now()
        guard try store.load().first(where: { $0.id == goal.id }) == goal,
              try occurrences.load().contains(occurrence),
              let window = goal.schedule.occurrence(containing: checkedAt),
              window.startsAt == occurrence.startsAt, window.endsAt == occurrence.endsAt
        else { throw ServiceError.changed }
        let status: ResultStatus
        let observedAt: Date
        if let observation,
           case .measured = goal.evaluate(at: checkedAt, observation: observation),
           observation.progress.observedAt <= checkedAt {
            status = observation.progress.satisfied ? .satisfied : .pending
            observedAt = observation.progress.observedAt
        } else {
            status = .unavailable
            observedAt = checkedAt
        }
        let expiresAt = min(observedAt.addingTimeInterval(3600), occurrence.endsAt)
        guard expiresAt > checkedAt else { throw ServiceError.changed }
        return PreparedResult(
            occurrenceID: occurrence.occurrenceID, conditionID: occurrence.conditionID,
            revision: occurrence.revision, status: status,
            observedAt: observedAt, expiresAt: expiresAt
        )
    }

    /// Locks the saved rule and occurrence until the sealed record is durably queued.
    public func enqueueResult(
        _ prepared: PreparedResult, writerDeviceID: UUID, occurrences: CommitmentOccurrenceStore,
        outbox: EncryptedRecordOutbox,
        seal: (PreparedResult, Int, Int) throws -> Data
    ) throws -> EncryptedRecordOutbox.Entry {
        guard outbox.writerDeviceID == writerDeviceID,
              let reference = try occurrences.load()
                  .first(where: { $0.occurrenceID == prepared.occurrenceID })
        else { throw ServiceError.changed }
        return try store.withCurrent(id: reference.goalID, revision: prepared.revision) { goal in
            try occurrences.withCurrent(id: prepared.occurrenceID) { occurrence in
                guard occurrence.verificationAuthorized, occurrence == reference,
                      occurrence.conditionID == prepared.conditionID,
                      occurrence.revision == prepared.revision,
                      occurrence.verifierDeviceID == writerDeviceID
                else { throw ServiceError.changed }
                @MainActor func validateTime() throws {
                    let current = now()
                    guard let window = goal.schedule.occurrence(containing: current),
                          window.startsAt == occurrence.startsAt,
                          window.endsAt == occurrence.endsAt,
                          prepared.observedAt >= occurrence.startsAt,
                          prepared.observedAt <= current,
                          prepared.observedAt >= current.addingTimeInterval(-60),
                          prepared.expiresAt > current, prepared.expiresAt <= occurrence.endsAt
                    else { throw ServiceError.changed }
                }
                try validateTime()
                return try outbox
                    .enqueueVersioned(
                        recordID: prepared.conditionID,
                        reusePending: false
                    ) { counter, version in
                        try validateTime()
                        return try seal(prepared, counter, version)
                    }
            }
        }
    }

    // The caller must check that the owner's selected targets are currently enrolled devices.
    // The stores and signer remain injectable so this boundary can be verified without an account.
    // swiftlint:disable:next function_parameter_count
    public func enqueueDeviceOffer(
        occurrenceID: UUID, writerDeviceID: UUID, targets: [UUID],
        occurrences: CommitmentOccurrenceStore, outbox: EncryptedRecordOutbox,
        seal: (CommitmentTimeGoal, CommitmentOccurrenceStore.Occurrence, [UUID], Int, Int) throws
            -> Data
    ) throws -> EncryptedRecordOutbox.Entry {
        guard outbox.writerDeviceID == writerDeviceID, !targets.isEmpty, targets.count <= 32,
              Set(targets).count == targets.count,
              let reference = try occurrences.load()
                  .first(where: { $0.occurrenceID == occurrenceID })
        else { throw ServiceError.changed }
        return try store.withCurrent(id: reference.goalID, revision: reference.revision) { goal in
            try occurrences.withCurrent(id: occurrenceID) { occurrence in
                let current = now()
                guard occurrence == reference, occurrence.verificationAuthorized,
                      occurrence.verifierDeviceID == writerDeviceID,
                      let window = goal.schedule.occurrence(containing: occurrence.startsAt),
                      window.startsAt == occurrence.startsAt, window.endsAt == occurrence.endsAt,
                      current < occurrence.endsAt,
                      occurrence.startsAt <= current.addingTimeInterval(31 * 24 * 60 * 60)
                else { throw ServiceError.changed }
                return try outbox
                    .enqueueVersioned(
                        recordID: occurrenceID,
                        newRecordOnly: true
                    ) { counter, version in
                        guard now() < occurrence.endsAt else { throw ServiceError.changed }
                        return try seal(goal, occurrence, targets, counter, version)
                    }
            }
        }
    }
}
