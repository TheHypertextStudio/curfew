import Foundation

/// Local drafts. Saving a draft does not activate enforcement or synchronize it.
public final class CommitmentTimeGoalStore {
    public enum StoreError: Error, Equatable {
        case conflict
        case invalidData
    }

    private let url: URL
    private static let maximumBytes = 1_048_576
    private static let maximumGoals = 100

    public init(
        url: URL = SharedPaths.applicationSupport
            .appendingPathComponent("commitment-time-goals.json")
    ) {
        self.url = url
    }

    public func load() throws -> [CommitmentTimeGoal] {
        try MCPRequestQueue.withExclusiveLock(at: url) { try read() }
    }

    func withCurrent<T>(
        id: UUID,
        revision: Int,
        body: (CommitmentTimeGoal) throws -> T
    ) throws -> T {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            guard let goal = try read().first(where: { $0.id == id && $0.revision == revision })
            else { throw CommitmentTimeGoalService.ServiceError.changed }
            return try body(goal)
        }
    }

    /// A successful edit advances exactly one revision so old observations cannot release it.
    public func save(_ goal: CommitmentTimeGoal, expectedRevision: Int?) throws {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var goals = try read()
            if let index = goals.firstIndex(where: { $0.id == goal.id }) {
                let current = goals[index]
                guard expectedRevision == current.revision,
                      current.revision < Int.max,
                      goal.revision == current.revision + 1
                else { throw StoreError.conflict }
                goals[index] = goal
            } else {
                guard expectedRevision == nil, goal.revision == 1, goals.count < Self.maximumGoals
                else { throw StoreError.conflict }
                goals.append(goal)
            }
            try write(goals)
        }
    }

    public func remove(id: UUID, expectedRevision: Int) throws {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var goals = try read()
            guard let index = goals.firstIndex(where: { $0.id == id }),
                  goals[index].revision == expectedRevision else { throw StoreError.conflict }
            goals.remove(at: index)
            try write(goals)
        }
    }

    private func write(_ goals: [CommitmentTimeGoal]) throws {
        let data = try JSONEncoder().encode(goals)
        guard data.count <= Self.maximumBytes else { throw StoreError.invalidData }
        try BreakGlassPrivateFileWriter.write(data, to: url, replaceExisting: true)
    }

    private func read() throws -> [CommitmentTimeGoal] {
        guard let data = try BoundedRegularFileReader.read(url, maximumBytes: Self.maximumBytes)
        else { return [] }
        let goals = try JSONDecoder().decode([CommitmentTimeGoal].self, from: data)
        guard goals.count <= Self.maximumGoals, Set(goals.map(\.id)).count == goals.count
        else { throw StoreError.invalidData }
        return goals
    }
}
