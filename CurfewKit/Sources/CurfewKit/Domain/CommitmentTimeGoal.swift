import Foundation

/// A local commitment rule that interprets tracked human time reported by Docket.
public struct CommitmentTimeGoal: Codable, Equatable {
    /// A restriction selected on this Mac, identified by its application bundle.
    public struct Application: Codable, Equatable, Identifiable {
        public let bundleIdentifier: String
        public let name: String
        public var id: String {
            bundleIdentifier
        }

        public init(bundleIdentifier: String, name: String) throws {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bundleIdentifier.isEmpty, bundleIdentifier.count <= 255,
                  bundleIdentifier.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
                  !trimmedName.isEmpty, trimmedName.count <= 120
            else { throw ValidationError.invalidGoal }
            self.bundleIdentifier = bundleIdentifier
            self.name = trimmedName
        }
    }

    public enum ApplicationAccess: String, Codable, Hashable {
        case blockSelected
        case allowOnlySelected
    }

    public enum Limit: String, Codable, Hashable {
        case minimum
        case maximum
    }

    public struct Filter: Codable, Equatable {
        public let taskID: String?
        public let projectID: String?
        public let workspaceID: String?
        public let categoryID: String?
        public let includeManual: Bool

        public init(
            taskID: String? = nil, projectID: String? = nil, workspaceID: String? = nil,
            categoryID: String? = nil, includeManual: Bool = false
        ) {
            self.taskID = taskID
            self.projectID = projectID
            self.workspaceID = workspaceID
            self.categoryID = categoryID
            self.includeManual = includeManual
        }

        fileprivate var isValid: Bool {
            [taskID, projectID, workspaceID, categoryID].allSatisfy {
                $0.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? true
            }
        }
    }

    /// The caller must obtain progress from the authorized Docket connection.
    public struct Observation {
        public let goalID: UUID
        public let revision: Int
        public let occurrence: CommitmentSchedule.Occurrence
        public let progress: DocketTimeGoalProgress

        public init(
            goalID: UUID,
            revision: Int,
            occurrence: CommitmentSchedule.Occurrence,
            progress: DocketTimeGoalProgress
        ) {
            self.goalID = goalID
            self.revision = revision
            self.occurrence = occurrence
            self.progress = progress
        }
    }

    public enum Evaluation: Equatable, Sendable {
        case inactive
        case unavailable(shouldRestrict: Bool)
        case measured(elapsedMilliseconds: Int, shouldRestrict: Bool)

        public var shouldRestrict: Bool {
            switch self {
            case .inactive: false
            case .unavailable(let shouldRestrict), .measured(_, let shouldRestrict): shouldRestrict
            }
        }
    }

    public enum ValidationError: Error {
        case invalidGoal
    }

    public let id: UUID
    public let revision: Int
    public let title: String
    public let schedule: CommitmentSchedule
    public let targetMilliseconds: Int
    public let limit: Limit
    public let filter: Filter
    public let restrictWhenUnavailable: Bool
    public let applications: [Application]
    public let applicationAccess: ApplicationAccess

    public init(
        id: UUID, revision: Int, title: String, schedule: CommitmentSchedule,
        targetMilliseconds: Int, limit: Limit, filter: Filter, restrictWhenUnavailable: Bool,
        applications: [Application] = [], applicationAccess: ApplicationAccess = .blockSelected
    ) throws {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1 ... Int(Int32.max)).contains(revision), !trimmedTitle.isEmpty,
              trimmedTitle.count <= 120,
              (1 ... 2_678_400_000).contains(targetMilliseconds), filter.isValid,
              applications.count <= 500,
              Set(applications.map { $0.bundleIdentifier.lowercased() }).count == applications
                  .count,
              applications.allSatisfy({
                  !CommitmentProtectedApplications.contains(
                      $0.bundleIdentifier,
                      ownBundleIdentifier: nil
                  )
              })
        else { throw ValidationError.invalidGoal }
        self.id = id
        self.revision = revision
        self.title = trimmedTitle
        self.schedule = schedule
        self.targetMilliseconds = targetMilliseconds
        self.limit = limit
        self.filter = filter
        self.restrictWhenUnavailable = restrictWhenUnavailable
        self.applications = applications
        self.applicationAccess = applicationAccess
    }

    private enum CodingKeys: String, CodingKey {
        case id, revision, title, schedule, targetMilliseconds, limit, filter,
             restrictWhenUnavailable, applications, applicationAccess
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            revision: values.decode(Int.self, forKey: .revision),
            title: values.decode(String.self, forKey: .title),
            schedule: values.decode(CommitmentSchedule.self, forKey: .schedule),
            targetMilliseconds: values.decode(Int.self, forKey: .targetMilliseconds),
            limit: values.decode(Limit.self, forKey: .limit),
            filter: values.decode(Filter.self, forKey: .filter),
            restrictWhenUnavailable: values.decode(Bool.self, forKey: .restrictWhenUnavailable),
            applications: values.decodeIfPresent([Application].self, forKey: .applications) ?? [],
            applicationAccess: values.decodeIfPresent(
                ApplicationAccess.self,
                forKey: .applicationAccess
            ) ?? .blockSelected
        )
    }

    /// Build the query for the active occurrence, or return nil outside its window.
    public func query(at date: Date) throws -> DocketTimeGoalQuery? {
        guard let occurrence = schedule.occurrence(containing: date) else { return nil }
        let formatter = ISO8601DateFormatter()
        return try DocketTimeGoalQuery(
            start: formatter.string(from: occurrence.startsAt),
            end: formatter.string(from: occurrence.endsAt),
            targetMilliseconds: targetMilliseconds,
            taskID: filter.taskID, projectID: filter.projectID, workspaceID: filter.workspaceID,
            categoryID: filter.categoryID, includeManual: filter.includeManual
        )
    }

    /// An old result cannot change the policy of a different occurrence or revision.
    public func evaluate(at date: Date, observation: Observation?) -> Evaluation {
        guard let occurrence = schedule.occurrence(containing: date) else { return .inactive }
        guard let observation, observation.goalID == id, observation.revision == revision,
              observation.occurrence == occurrence,
              observation.progress.targetMilliseconds == targetMilliseconds,
              observation.progress.observedAt >= occurrence.startsAt,
              observation.progress.observedAt < occurrence.endsAt,
              observation.progress.observedAt <= date.addingTimeInterval(30),
              observation.progress.observedAt >= date.addingTimeInterval(-60)
        else { return .unavailable(shouldRestrict: restrictWhenUnavailable) }
        let reached = observation.progress.satisfied
        return .measured(
            elapsedMilliseconds: observation.progress.elapsedMilliseconds,
            shouldRestrict: limit == .minimum ? !reached : reached
        )
    }
}

/// Decoding runs the same validation as construction, so a tampered drafts
/// file cannot smuggle in an unusable bundle identifier.
public extension CommitmentTimeGoal.Application {
    private enum CodingKeys: String, CodingKey { case bundleIdentifier, name }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            bundleIdentifier: values.decode(String.self, forKey: .bundleIdentifier),
            name: values.decode(String.self, forKey: .name)
        )
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try values.encode(name, forKey: .name)
    }
}
