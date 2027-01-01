import Foundation

/// Who sent a request to start a work block from outside the app.
public nonisolated enum WorkBlockTriggerSource: String, Codable, Sendable {
    case cli
    case mcp
    case http
}

/// Starts a block for a saved profile until `until`, or extends the running
/// one. It is the Swift face of `WorkBlockStartRequest` in curfew-protocols'
/// `work-block.json`, and on purpose it has no way to end or shorten a block.
public nonisolated struct WorkBlockStartRequest: Codable, Equatable, Sendable {
    public static let schemaVersion = "work-block-start/1"
    public static let maximumProfileLength = 80

    public let id: UUID
    public let profile: String
    public let until: Date
    public let source: WorkBlockTriggerSource

    public init(id: UUID = UUID(), profile: String, until: Date, source: WorkBlockTriggerSource) {
        self.id = id
        self.profile = profile
        self.until = until
        self.source = source
    }

    /// Reads the shared wire body exactly: unknown fields, another schema
    /// version, an empty profile or a time that is not a UTC instant are refused.
    public static func decodeWire(_ data: Data, source: WorkBlockTriggerSource) throws -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["schemaVersion", "profile", "until"],
              object["schemaVersion"] as? String == schemaVersion
        else { throw WorkBlockStartError.malformedRequest }
        return try fromArguments(object, source: source)
    }

    /// Reads `profile` and `until` the way the MCP tool and the endpoint receive them.
    public static func fromArguments(
        _ object: [String: Any],
        source: WorkBlockTriggerSource
    ) throws -> Self {
        guard let profile = object["profile"] as? String,
              !profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              profile.count <= maximumProfileLength,
              let text = object["until"] as? String,
              let until = parseInstant(text)
        else { throw WorkBlockStartError.malformedRequest }
        return Self(profile: profile, until: until, source: source)
    }

    static func parseInstant(_ text: String) -> Date? {
        guard text.hasSuffix("Z") else { return nil }
        let whole = ISO8601DateFormatter()
        if let date = whole.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

public extension WorkBlockStartRequest {
    /// The profile the request names, after the checks every caller shares, so
    /// the command line can refuse a bad request before it reaches the app.
    func validate(profiles: [WorkBlockProfile], at date: Date) throws -> WorkBlockProfile {
        guard let profile = WorkBlockProfile.named(profile, in: profiles) else {
            throw WorkBlockStartError.unknownProfile(profile)
        }
        guard until > date else { throw WorkBlockStartError.endIsNotInTheFuture }
        let hours = WorkBlockEngine.maximumTriggeredHours
        guard until <= date.addingTimeInterval(TimeInterval(hours) * 3600) else {
            throw WorkBlockStartError.tooLong(maximumHours: hours)
        }
        return profile
    }
}

public nonisolated enum WorkBlockStartStatus: String, Codable, Sendable {
    case started
    case extended
    case unchanged
}

public nonisolated struct WorkBlockStartResult: Codable, Equatable, Sendable {
    public let status: WorkBlockStartStatus
    public let profile: String
    /// The block's planned end after the request; never earlier than before it.
    public let until: Date

    public init(status: WorkBlockStartStatus, profile: String, until: Date) {
        self.status = status
        self.profile = profile
        self.until = until
    }

    /// The wire body of `WorkBlockStartResult` in curfew-protocols.
    public var wireObject: [String: String] {
        [
            "status": status.rawValue,
            "profile": profile,
            "until": ISO8601DateFormatter().string(from: until)
        ]
    }
}

public nonisolated enum WorkBlockStartError: Error, Equatable, Codable, Sendable, LocalizedError {
    case malformedRequest
    case unknownProfile(String)
    case endIsNotInTheFuture
    case tooLong(maximumHours: Int)

    public var errorDescription: String? {
        switch self {
        case .malformedRequest:
            String(
                localized: "The request needs a profile name and an end time in UTC, such as 2027-01-15T08:00:00Z.",
                bundle: .module,
                comment: "Error when a work block start request is malformed."
            )
        case .unknownProfile(let name):
            String(
                localized: "No work block profile is named \u{201C}\(name)\u{201D}.",
                bundle: .module,
                comment: "Error when a requested work block profile does not exist."
            )
        case .endIsNotInTheFuture:
            String(
                localized: "The end time has already passed.",
                bundle: .module,
                comment: "Error when a work block end time is in the past."
            )
        case .tooLong(let hours):
            String(
                localized: "A work block started this way can run at most \(hours) hour(s).",
                bundle: .module,
                comment: "Error when a triggered work block exceeds the maximum duration."
            )
        }
    }
}

public extension WorkBlockProfile {
    /// The profile whose name equals `name`, ignoring case and accents. Unlike
    /// ``matching(title:in:)`` it never falls back to the default profile,
    /// because a script that names a profile means that one.
    static func named(_ name: String, in profiles: [Self]) -> Self? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return profiles.first {
            $0.name
                .compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) ==
                .orderedSame
        }
    }
}

public extension WorkBlockEngine {
    /// A script can commit the owner to at most this much at once.
    static let maximumTriggeredHours = 12

    /// Starts or extends the block for a request. Repeating a request for the
    /// same profile reaches the same block, so a later end extends it and an
    /// earlier end changes nothing.
    mutating func start(
        _ request: WorkBlockStartRequest,
        profiles: [WorkBlockProfile],
        at date: Date
    ) throws -> WorkBlockStartResult {
        let profile = try request.validate(profiles: profiles, at: date)
        let key = "profile:\(profile.id.uuidString)"
        let previousEnd = blocks
            .first { $0.source == .hook && $0.key == key && $0.isRunning(at: date) }?.plannedEnd
        submit(WorkBlockObservation(
            source: .hook,
            key: key,
            title: profile.name,
            start: date,
            plannedEnd: request.until,
            allowList: profile.allowList,
            observedAt: date
        ))
        let until = max(previousEnd ?? request.until, request.until)
        let status: WorkBlockStartStatus = switch previousEnd {
        case nil: .started
        case .some(let end) where request.until > end: .extended
        default: .unchanged
        }
        return WorkBlockStartResult(status: status, profile: profile.name, until: until)
    }
}
