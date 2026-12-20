import Foundation

public nonisolated enum BrowserNativeError: Error, Equatable {
    case messageTooLarge
    case invalidRequest
    case unauthorizedCaller
    case invalidIdentity
    case unsafeFile
    case invalidSignature
    case queueFull
    case inactiveInstallation
}

public nonisolated enum BrowserNativeJSON {
    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        // Escaping slashes in the base64 envelope makes its expansion depend
        // on request bytes. Fixed base64 expansion keeps 128 bounded requests
        // below the signed-record reader limit, including Unicode answers.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}

public nonisolated enum BrowserNativeFraming {
    public static let maximumInboundBytes = 64 * 1024 * 1024
    public static let maximumOutboundBytes = 1024 * 1024

    public static func take(from buffer: inout Data) throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let length = buffer.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        guard length <= maximumInboundBytes else { throw BrowserNativeError.messageTooLarge }
        guard buffer.count >= length + 4 else { return nil }
        let result = Data(buffer.dropFirst(4).prefix(length))
        buffer.removeFirst(length + 4)
        return result
    }

    public static func encode(_ data: Data) throws -> Data {
        guard data.count <= maximumOutboundBytes else { throw BrowserNativeError.messageTooLarge }
        var length = UInt32(data.count)
        return withUnsafeBytes(of: &length) { Data($0) } + data
    }
}

public nonisolated struct BrowserNativeRequest: Codable, Equatable, Sendable {
    public static let maximumEncodedBytes = 20 * 1024
    public nonisolated enum MessageType: String, Codable, Sendable {
        case getPolicy = "get_policy"
        case reviewDestination = "review_destination"
        case heartbeat
        /// A window in the extension's own Chrome profile gained or lost focus.
        case focus
        /// The blocked page asks for the running work block's one break.
        case takeBreak = "take_break"
        /// The blocked page asks Curfew to open Settings on Work blocks.
        case openSettings = "open_settings"
        /// A tab tried a site outside the work block's list, and the
        /// extension asks whether it belongs to the work.
        case judgeDestination = "judge_destination"
    }

    public let schemaVersion: String
    public let requestID: String
    public let type: MessageType
    public let knownPolicyRevision: String?
    public let sessionID: UUID?
    public let destination: NormalizedHTTPDestination?
    public var justification: String?
    public var challengeAnswer: String?
    /// The extension's random per-profile key: 32 lowercase hex characters.
    public var profileKey: String?
    public var focused: Bool?
    /// The tab's title when Chrome knows it, for the judge.
    public var tabTitle: String?

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumEncodedBytes,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let typeValue = object["type"] as? String,
              let type = MessageType(rawValue: typeValue)
        else { throw BrowserNativeError.invalidRequest }
        let keys = try allowedKeys(for: type, in: object)
        guard Set(object.keys).isSubset(of: keys) else { throw BrowserNativeError.invalidRequest }
        let result = try BrowserNativeJSON.decode(Self.self, from: data)
        guard try BrowserNativeJSON.encode(result).count <= maximumEncodedBytes else {
            throw BrowserNativeError.messageTooLarge
        }
        try result.validate(for: type)
        return result
    }

    private func validate(for type: MessageType) throws {
        guard schemaVersion == "browser-host/1",
              !requestID.isEmpty, requestID.utf8.count <= 128
        else { throw BrowserNativeError.invalidRequest }
        switch type {
        case .reviewDestination:
            try validateReviewDestination()
        case .takeBreak:
            guard sessionID != nil else { throw BrowserNativeError.invalidRequest }
        case .judgeDestination:
            guard sessionID != nil, destination != nil,
                  (tabTitle?.utf16.count ?? 0) <= 512
            else { throw BrowserNativeError.invalidRequest }
        default:
            break
        }
        if let key = profileKey, !Self.isProfileKey(key) {
            throw BrowserNativeError.invalidRequest
        }
        if let revision = knownPolicyRevision,
           revision.isEmpty || revision.utf8.count > 128 {
            throw BrowserNativeError.invalidRequest
        }
    }

    private func validateReviewDestination() throws {
        guard sessionID != nil, destination != nil,
              let justification,
              justification == justification.trimmingCharacters(in: .whitespacesAndNewlines),
              (20 ... 1000).contains(justification.utf16.count),
              justification.utf8.count <= 8192,
              (challengeAnswer?.utf16.count ?? 1) <= 1000,
              challengeAnswer?.isEmpty == false || challengeAnswer == nil,
              (challengeAnswer?.utf8.count ?? 0) <= 8192
        else { throw BrowserNativeError.invalidRequest }
    }

    /// The keys each message type may carry, after checking the fields that
    /// type requires.
    private static func allowedKeys(
        for type: MessageType,
        in object: [String: Any]
    ) throws -> Set<String> {
        var keys: Set = ["schemaVersion", "requestId", "type"]
        if type == .getPolicy {
            keys.insert("knownPolicyRevision")
        }
        if type == .heartbeat {
            keys.insert("profileKey")
        }
        if type == .focus {
            keys.formUnion(["profileKey", "focused"])
            guard object["focused"] is Bool, object["profileKey"] != nil
            else { throw BrowserNativeError.invalidRequest }
        }
        if type == .takeBreak {
            keys.insert("sessionId")
        }
        if type == .judgeDestination {
            keys.formUnion(["sessionId", "destination", "tabTitle", "profileKey"])
        }
        if type == .reviewDestination || type == .judgeDestination {
            if type == .reviewDestination {
                keys.formUnion(["sessionId", "destination", "justification", "challengeAnswer"])
            }
            guard let destination = object["destination"] as? [String: Any],
                  Set(destination.keys) == ["origin", "path"],
                  let origin = destination["origin"] as? String,
                  let path = destination["path"] as? String
            else { throw BrowserNativeError.invalidRequest }
            _ = try BrowserDestinationScope.validatedOrigin(origin)
            _ = try BrowserDestinationScope.validatedPathPrefix(origin: origin, path: path)
        }
        return keys
    }

    static func isProfileKey(_ key: String) -> Bool {
        key.utf8.count == 32 && key.utf8
            .allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, type, knownPolicyRevision, destination, justification, challengeAnswer
        case profileKey, focused, tabTitle
        case requestID = "requestId"
        case sessionID = "sessionId"
    }
}

public nonisolated struct BrowserNativeReviewResult: Codable, Equatable, Sendable {
    public let decision: String
    public let reason: String
    public let scope: BrowserDestinationScope?
    public let question: String?

    public init(
        decision: String,
        reason: String,
        scope: BrowserDestinationScope? = nil,
        question: String? = nil
    ) {
        self.decision = decision
        self.reason = reason
        self.scope = scope
        self.question = question
    }
}

public nonisolated struct BrowserNativeResponse: Codable, Sendable {
    public let schemaVersion = "browser-host/1"
    public let requestID: String
    public let type: BrowserNativeRequest.MessageType
    public var policy: BrowserPolicySnapshot?
    public var result: BrowserNativeReviewResult?
    public var error: String?
    public var policyRevision: String?
    public var generatedAt: Date

    public init(requestID: String, type: BrowserNativeRequest.MessageType, at date: Date = Date()) {
        self.requestID = requestID
        self.type = type
        self.generatedAt = date
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, type, policy, result, error, policyRevision, generatedAt
        case requestID = "requestId"
    }
}
