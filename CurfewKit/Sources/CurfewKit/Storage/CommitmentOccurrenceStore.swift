import Foundation

/// Records identities and verifier authority for explicitly activated windows.
/// Reserving an identity does not itself enable or synchronize restrictions.
public final class CommitmentOccurrenceStore: Sendable {
    public struct Occurrence: Codable, Equatable, Sendable {
        public let occurrenceID: UUID
        public let conditionID: UUID
        public let goalID: UUID
        public let revision: Int
        public let startsAt: Date
        public let endsAt: Date
        public let verifierDeviceID: UUID
        private let authorized: Bool?
        public var verificationAuthorized: Bool {
            authorized ?? false
        }

        fileprivate func authorizingVerification(_ value: Bool) -> Self {
            Self(
                occurrenceID: occurrenceID, conditionID: conditionID, goalID: goalID,
                revision: revision, startsAt: startsAt, endsAt: endsAt,
                verifierDeviceID: verifierDeviceID, authorized: value
            )
        }

        fileprivate init(
            occurrenceID: UUID, conditionID: UUID, goalID: UUID, revision: Int,
            startsAt: Date, endsAt: Date, verifierDeviceID: UUID, authorized: Bool? = nil
        ) {
            self.occurrenceID = occurrenceID
            self.conditionID = conditionID
            self.goalID = goalID
            self.revision = revision
            self.startsAt = startsAt
            self.endsAt = endsAt
            self.verifierDeviceID = verifierDeviceID
            self.authorized = authorized
        }
    }

    public enum StoreError: Error, Equatable {
        case conflict
        case invalidData
    }

    private let url: URL
    private static let maximumBytes = 1_048_576
    private static let maximumOccurrences = 2000
    private static let maximumDuration: TimeInterval = 31 * 24 * 60 * 60

    public init(
        url: URL = SharedPaths.applicationSupport
            .appendingPathComponent("commitment-occurrences.json")
    ) {
        self.url = url
    }

    public func load() throws -> [Occurrence] {
        try MCPRequestQueue.withExclusiveLock(at: url) { try read() }
    }

    func withCurrent<T>(id: UUID, body: (Occurrence) throws -> T) throws -> T {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            guard let occurrence = try read().first(where: { $0.occurrenceID == id })
            else { throw CommitmentTimeGoalService.ServiceError.changed }
            return try body(occurrence)
        }
    }

    /// Call only after the owner explicitly enables or disables verification for this occurrence.
    public func setVerificationAuthorized(_ authorized: Bool, occurrenceID: UUID) throws {
        try MCPRequestQueue.withExclusiveLock(at: url) {
            var occurrences = try read()
            guard let index = occurrences.firstIndex(where: { $0.occurrenceID == occurrenceID })
            else { throw StoreError.conflict }
            occurrences[index] = occurrences[index].authorizingVerification(authorized)
            let data = try JSONEncoder().encode(occurrences)
            guard data.count <= Self.maximumBytes else { throw StoreError.invalidData }
            try BreakGlassPrivateFileWriter.write(data, to: url, replaceExisting: true)
        }
    }

    /// Repeated activation of the same window returns its original identity and authority.
    public func activate(
        goalID: UUID, revision: Int, startsAt: Date, endsAt: Date, verifierDeviceID: UUID
    ) throws -> Occurrence {
        guard Self.valid(revision: revision, startsAt: startsAt, endsAt: endsAt) else {
            throw StoreError.invalidData
        }
        return try MCPRequestQueue.withExclusiveLock(at: url) {
            var occurrences = try read()
            let overlapping = occurrences.filter {
                $0.goalID == goalID && $0.startsAt < endsAt && startsAt < $0.endsAt
            }
            if let existing = overlapping.first {
                guard overlapping.count == 1, existing.revision == revision,
                      existing.startsAt == startsAt, existing.endsAt == endsAt,
                      existing.verifierDeviceID == verifierDeviceID
                else { throw StoreError.conflict }
                return existing
            }
            guard occurrences.count < Self.maximumOccurrences else { throw StoreError.invalidData }
            let occurrence = Occurrence(
                occurrenceID: UUID(), conditionID: UUID(), goalID: goalID, revision: revision,
                startsAt: startsAt, endsAt: endsAt, verifierDeviceID: verifierDeviceID
            )
            occurrences.append(occurrence)
            let data = try JSONEncoder().encode(occurrences)
            guard data.count <= Self.maximumBytes else { throw StoreError.invalidData }
            try BreakGlassPrivateFileWriter.write(data, to: url, replaceExisting: true)
            return occurrence
        }
    }

    private static func valid(revision: Int, startsAt: Date, endsAt: Date) -> Bool {
        let start = startsAt.timeIntervalSince1970
        let end = endsAt.timeIntervalSince1970
        return (1 ... Int(Int32.max)).contains(revision) && start.isFinite && end.isFinite &&
            start.rounded(.down) == start && end.rounded(.down) == end &&
            end > start && end - start <= maximumDuration
    }

    private func read() throws -> [Occurrence] {
        guard let data = try BoundedRegularFileReader.read(url, maximumBytes: Self.maximumBytes)
        else { return [] }
        let occurrences = try JSONDecoder().decode([Occurrence].self, from: data)
        guard occurrences.count <= Self.maximumOccurrences,
              Set(occurrences.map(\.occurrenceID)).count == occurrences.count,
              Set(occurrences.map(\.conditionID)).count == occurrences.count,
              Set(occurrences.map(\.occurrenceID))
                  .isDisjoint(with: Set(occurrences.map(\.conditionID))),
              occurrences.allSatisfy({ Self.valid(
                  revision: $0.revision,
                  startsAt: $0.startsAt,
                  endsAt: $0.endsAt
              ) })
        else { throw StoreError.invalidData }
        let byGoal = Dictionary(grouping: occurrences, by: \.goalID)
        for windows in byGoal.values {
            let sorted = windows.sorted { $0.startsAt < $1.startsAt }
            guard zip(sorted, sorted.dropFirst()).allSatisfy({ $0.endsAt <= $1.startsAt })
            else { throw StoreError.invalidData }
        }
        return occurrences
    }
}
