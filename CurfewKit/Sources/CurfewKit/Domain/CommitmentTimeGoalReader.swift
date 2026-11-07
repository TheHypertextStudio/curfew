import Foundation

/// Reads a Docket result and binds it to the occurrence that made the request.
@MainActor
public final class CommitmentTimeGoalReader {
    private let fetch: @MainActor (DocketTimeGoalQuery) async throws -> DocketTimeGoalProgress

    public init(
        fetch: @escaping @MainActor (DocketTimeGoalQuery) async throws
            -> DocketTimeGoalProgress
    ) {
        self.fetch = fetch
    }

    public func read(
        _ goal: CommitmentTimeGoal, at date: Date
    ) async throws -> CommitmentTimeGoal.Observation? {
        guard let occurrence = goal.schedule.occurrence(containing: date),
              let query = try goal.query(at: date)
        else { return nil }
        let progress = try await fetch(query)
        return CommitmentTimeGoal.Observation(
            goalID: goal.id, revision: goal.revision, occurrence: occurrence, progress: progress
        )
    }
}
