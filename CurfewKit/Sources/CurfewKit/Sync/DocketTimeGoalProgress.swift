import Foundation

/// A fresh Docket time-goal result after the caller verifies its authorization.
public struct DocketTimeGoalProgress: Equatable, Sendable {
    public let elapsedMilliseconds: Int
    public let targetMilliseconds: Int
    public let satisfied: Bool
    public let observedAt: Date

    public enum ValidationError: Error {
        case invalidResult
    }

    /// Reject results that cannot safely describe the requested goal at the current time.
    public static func decode(
        _ data: Data,
        targetMilliseconds: Int,
        now: Date
    ) throws -> DocketTimeGoalProgress {
        struct Wire: Decodable {
            let elapsedMs: Int
            let targetMs: Int
            let satisfied: Bool
            let observedAt: String
        }
        let wire = try JSONDecoder().decode(Wire.self, from: data)
        let formatter = ISO8601DateFormatter()
        let plain = formatter.date(from: wire.observedAt)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let observedAt = plain ?? formatter.date(from: wire.observedAt),
              targetMilliseconds > 0,
              wire.targetMs == targetMilliseconds,
              wire.elapsedMs >= 0,
              wire.satisfied == (wire.elapsedMs >= wire.targetMs),
              observedAt <= now.addingTimeInterval(30),
              observedAt >= now.addingTimeInterval(-60)
        else { throw ValidationError.invalidResult }
        return DocketTimeGoalProgress(
            elapsedMilliseconds: wire.elapsedMs,
            targetMilliseconds: wire.targetMs,
            satisfied: wire.satisfied,
            observedAt: observedAt
        )
    }
}

/// A user-selected period and optional work filters for a Docket time goal.
public struct DocketTimeGoalQuery: Encodable, Sendable {
    public let start: String
    public let end: String
    public let targetMilliseconds: Int
    public let taskID: String?
    public let projectID: String?
    public let workspaceID: String?
    public let categoryID: String?
    public let includeManual: Bool

    private enum CodingKeys: String, CodingKey {
        case start, end, includeManual
        case targetMilliseconds = "targetMs"
        case taskID = "taskId"
        case projectID = "projectId"
        case workspaceID = "workspaceId"
        case categoryID = "categoryId"
    }

    public init(
        start: String, end: String, targetMilliseconds: Int,
        taskID: String? = nil, projectID: String? = nil, workspaceID: String? = nil,
        categoryID: String? = nil, includeManual: Bool = false
    ) throws {
        guard let startsAt = Self.parseUTC(start), let endsAt = Self.parseUTC(end),
              endsAt > startsAt, endsAt.timeIntervalSince(startsAt) <= 31 * 86400,
              targetMilliseconds > 0, targetMilliseconds <= 2_678_400_000,
              [taskID, projectID, workspaceID, categoryID]
                  .allSatisfy({ $0.map { !$0.isEmpty } ?? true })
        else { throw DocketTimeGoalProgress.ValidationError.invalidResult }
        self.start = start
        self.end = end
        self.targetMilliseconds = targetMilliseconds
        self.taskID = taskID
        self.projectID = projectID
        self.workspaceID = workspaceID
        self.categoryID = categoryID
        self.includeManual = includeManual
    }

    private static func parseUTC(_ value: String) -> Date? {
        guard value.hasSuffix("Z") else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }
}
