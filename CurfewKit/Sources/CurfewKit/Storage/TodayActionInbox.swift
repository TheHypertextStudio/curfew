import Darwin
import Foundation

/// Something a person asked Today to do from `curfew-ctl`.
public enum TodayAction: Equatable, Sendable {
    /// Name today's one thing, as Sunrise's first answer would.
    case setOneThing(String)
    /// Tick or untick today's one thing.
    case markOneThing(done: Bool)
    /// Take one of this week's extensions.
    case moreTime
    /// Call it a day: lock now until the scheduled unlock.
    case lock
}

/// The app's answer to a ``TodayActionRequest``.
public enum TodayActionOutcome: String, Codable, Sendable {
    case applied
    case refused
}

/// One Today action waiting for, or answered by, the running app.
public struct TodayActionRequest: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let action: TodayAction
    public let requestedAt: Date
    /// When the app started acting on the request. From then on the request
    /// stays until the app answers, so the requester never reports a change
    /// that is already under way as unchanged.
    public var claimedAt: Date?
    public var outcome: TodayActionOutcome?
    /// Why the app refused, in words the person can act on.
    public var detail: String?
    public var resolvedAt: Date?

    /// Whether the app may still act on the request. Later than this, the
    /// person has stopped waiting, so acting would surprise them.
    public func isFresh(at date: Date) -> Bool {
        requestedAt <= date.addingTimeInterval(5) &&
            date.timeIntervalSince(requestedAt) <= TodayActionInbox.maximumAge
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, text, done, requestedAt, claimedAt, outcome, detail, resolvedAt
    }

    init(id: UUID, action: TodayAction, requestedAt: Date) {
        self.id = id
        self.action = action
        self.requestedAt = requestedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.requestedAt = try container.decode(Date.self, forKey: .requestedAt)
        self.claimedAt = try container.decodeIfPresent(Date.self, forKey: .claimedAt)
        self.outcome = try container.decodeIfPresent(TodayActionOutcome.self, forKey: .outcome)
        self.detail = try container.decodeIfPresent(String.self, forKey: .detail)
        self.resolvedAt = try container.decodeIfPresent(Date.self, forKey: .resolvedAt)
        switch try container.decode(String.self, forKey: .kind) {
        case "one_thing": self.action = try .setOneThing(container.decode(
                String.self,
                forKey: .text
            ))
        case "one_thing_done": self.action = try .markOneThing(
                done: container.decode(Bool.self, forKey: .done)
            )
        case "more_time": self.action = .moreTime
        case "lock": self.action = .lock
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "Unknown Today action"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(requestedAt, forKey: .requestedAt)
        try container.encodeIfPresent(claimedAt, forKey: .claimedAt)
        try container.encodeIfPresent(outcome, forKey: .outcome)
        try container.encodeIfPresent(detail, forKey: .detail)
        try container.encodeIfPresent(resolvedAt, forKey: .resolvedAt)
        switch action {
        case .setOneThing(let text):
            try container.encode("one_thing", forKey: .kind)
            try container.encode(text, forKey: .text)
        case .markOneThing(let done):
            try container.encode("one_thing_done", forKey: .kind)
            try container.encode(done, forKey: .done)
        case .moreTime: try container.encode("more_time", forKey: .kind)
        case .lock: try container.encode("lock", forKey: .kind)
        }
    }
}

/// The file `curfew-ctl` uses to ask the running app for a Today action.
///
/// Today's actions change live enforcement state that only the app holds, so
/// the CLI never writes that state itself. It files a request here, touches
/// the external-preferences stamp, and waits for the app to run the same
/// method its own Today button runs. A request the app has not answered
/// within ``maximumAge`` is dead: the app skips it and the CLI withdraws it,
/// so a lock can never fire long after someone stopped waiting for it.
public struct TodayActionInbox: Sendable {
    public static let maximumAge: TimeInterval = 30
    private static let maximumBytes = 64 * 1024

    public let fileURL: URL

    public init(directory: URL = SharedPaths.applicationSupport) {
        self.fileURL = directory.appendingPathComponent("today-actions.json")
    }

    @discardableResult
    public func submit(
        _ action: TodayAction, at date: Date, id: UUID = UUID()
    ) throws -> TodayActionRequest {
        let request = TodayActionRequest(id: id, action: action, requestedAt: date)
        try update(at: date) { $0.append(request) }
        return request
    }

    public func pending(at date: Date) throws -> [TodayActionRequest] {
        try load().filter { $0.claimedAt == nil && $0.outcome == nil && $0.isFresh(at: date) }
    }

    /// Marks a fresh, unclaimed request as started. Returns `false` when the
    /// requester withdrew it or another pass already started it, so the
    /// caller must not act.
    public func claim(id: UUID, at date: Date) throws -> Bool {
        var claimed = false
        try update(at: date) { requests in
            guard let index = requests.firstIndex(where: {
                $0.id == id && $0.claimedAt == nil && $0.outcome == nil && $0.isFresh(at: date)
            }) else { return }
            requests[index].claimedAt = date
            claimed = true
        }
        return claimed
    }

    public func request(id: UUID) throws -> TodayActionRequest? {
        try load().first { $0.id == id }
    }

    public func resolve(
        id: UUID, outcome: TodayActionOutcome, detail: String?, at date: Date
    ) throws {
        try update(at: date) { requests in
            guard let index = requests.firstIndex(where: { $0.id == id && $0.outcome == nil })
            else { return }
            requests[index].outcome = outcome
            requests[index].detail = detail
            requests[index].resolvedAt = date
        }
    }

    /// Removes a request the app has not started. Returns the request when the
    /// app already started or answered it, so the caller waits for or reports
    /// what happened.
    public func withdraw(id: UUID) throws -> TodayActionRequest? {
        var kept: TodayActionRequest?
        try update(at: nil) { requests in
            kept = requests.first { $0.id == id && ($0.claimedAt != nil || $0.outcome != nil) }
            requests.removeAll { $0.id == id && $0.claimedAt == nil && $0.outcome == nil }
        }
        return kept
    }

    private func load() throws -> [TodayActionRequest] {
        guard let data = try BoundedRegularFileReader.read(
            fileURL, maximumBytes: Self.maximumBytes
        ) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([TodayActionRequest].self, from: data)
    }

    private func update(at date: Date?, _ change: (inout [TodayActionRequest]) -> Void) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let descriptor = Darwin.open(
            fileURL.appendingPathExtension("lock").path,
            O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(descriptor) }
        guard Darwin.lockf(descriptor, F_LOCK, 0) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { Darwin.lockf(descriptor, F_ULOCK, 0) }
        var requests = try load()
        change(&requests)
        if let date {
            requests.removeAll { request in
                guard let settledAt = request.resolvedAt ?? request.claimedAt else {
                    return !request.isFresh(at: date)
                }
                return date.timeIntervalSince(settledAt) > 120
            }
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(requests).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: fileURL.path
        )
    }
}
