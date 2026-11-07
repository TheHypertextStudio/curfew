import Foundation

/// Checks a saved local goal without applying an obsolete asynchronous result.
@MainActor
public final class CommitmentTimeGoalService {
    public enum ServiceError: Error, Equatable {
        case missing
        case changed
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
}
