import Foundation

/// Checks a saved local goal without applying an obsolete asynchronous result.
@MainActor
public final class CommitmentTimeGoalService {
    public enum ServiceError: Error, Equatable {
        case missing
        case changed
    }

    public struct PreparedResult: Equatable {
        public let occurrenceID: UUID
        public let conditionID: UUID
        public let revision: Int
        public let satisfied: Bool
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
        guard occurrence.verifierDeviceID == writerDeviceID,
              let goal = try store.load().first(where: { $0.id == occurrence.goalID }),
              goal.revision == occurrence.revision,
              let window = goal.schedule.occurrence(containing: now()),
              window.startsAt == occurrence.startsAt, window.endsAt == occurrence.endsAt
        else { throw ServiceError.changed }
        let observation = try await reader.read(goal, at: now())
        let checkedAt = now()
        guard try store.load().first(where: { $0.id == goal.id }) == goal,
              try occurrences.load().contains(occurrence),
              let observation,
              case .measured = goal.evaluate(at: checkedAt, observation: observation),
              observation.progress.observedAt <= checkedAt
        else { throw ServiceError.changed }
        let observedAt = observation.progress.observedAt
        let expiresAt = min(observedAt.addingTimeInterval(3600), occurrence.endsAt)
        guard expiresAt > checkedAt else { throw ServiceError.changed }
        return PreparedResult(
            occurrenceID: occurrence.occurrenceID, conditionID: occurrence.conditionID,
            revision: occurrence.revision, satisfied: observation.progress.satisfied,
            observedAt: observedAt, expiresAt: expiresAt
        )
    }
}
