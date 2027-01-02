import CurfewKit
import Foundation

nonisolated struct DocketTaskStateObservation: Equatable, Sendable {
    let taskID: String
    let stateType: String
    let archivedAt: Date?
    let observedAt: Date

    init(taskID: String, stateType: String, archivedAt: Date? = nil, observedAt: Date) {
        self.taskID = taskID
        self.stateType = stateType
        self.archivedAt = archivedAt
        self.observedAt = observedAt
    }

    var isTerminal: Bool {
        archivedAt != nil || DocketActiveWorkTask.isTerminal(stateType)
    }
}

nonisolated struct DocketDestinationReviewInput: Codable, Equatable, Sendable {
    struct Destination: Codable, Equatable, Sendable {
        let origin: String
        let path: String
    }

    let organizationID: String
    let taskID: String
    let destination: Destination
    let justification: String
    let challengeAnswer: String?

    private enum CodingKeys: String, CodingKey {
        case destination, justification, challengeAnswer
        case organizationID = "organizationId"
        case taskID = "taskId"
    }
}

nonisolated enum DocketDestinationReview: Equatable, Sendable {
    case grant(reason: String, scope: BrowserDestinationScope)
    case challenge(reason: String, question: String)
    case deny(reason: String)

    var isGrant: Bool {
        if case .grant = self {
            return true
        }
        return false
    }
}

nonisolated enum DocketMCPWire {
    static func decodeActiveWork(_ data: Data) throws -> DocketActiveWork {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            guard let date = Self.iso8601.date(from: value) ?? Self.iso8601Fractional
                .date(from: value)
            else { throw DocketClientError.invalidResponse }
            return date
        }
        let work = try decoder.decode(DocketActiveWork.self, from: data)
        guard work.schemaVersion == "active-work/1" else {
            throw DocketClientError.invalidResponse
        }
        return work
    }

    static func decodeReview(_ data: Data) throws -> DocketDestinationReview {
        let object = try jsonObject(data)
        guard let decision = object["decision"] as? String,
              let reason = object["reason"] as? String,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw DocketClientError.invalidResponse }
        let hasScope = object.keys.contains("scope")
        let hasQuestion = object.keys.contains("question")
        switch decision {
        case "grant":
            guard !hasQuestion,
                  let scope = object["scope"] as? [String: Any],
                  let kind = scope["kind"] as? String,
                  let value = scope["value"] as? String,
                  !kind.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw DocketClientError.invalidResponse }
            if kind == "origin" {
                return try .grant(
                    reason: reason,
                    scope: BrowserDestinationScope.validatedOrigin(value)
                )
            }
            guard kind == "path_prefix",
                  let scope = try? BrowserDestinationScope.validatedPathPrefix(value)
            else { throw DocketClientError.invalidResponse }
            return .grant(reason: reason, scope: scope)
        case "challenge":
            guard !hasScope,
                  let question = object["question"] as? String,
                  !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw DocketClientError.invalidResponse
            }
            return .challenge(reason: reason, question: question)
        case "deny":
            guard !hasScope, !hasQuestion else {
                throw DocketClientError.invalidResponse
            }
            return .deny(reason: reason)
        default:
            throw DocketClientError.invalidResponse
        }
    }

    static func decodeDirective(_ data: Data) throws -> DocketDirective {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            guard let date = Self.iso8601.date(from: value) ?? Self.iso8601Fractional
                .date(from: value)
            else { throw DocketClientError.invalidResponse }
            return date
        }
        let directive = try decoder.decode(DocketDirective.self, from: data)
        guard directive.schemaVersion == "directive/1" else {
            throw DocketClientError.invalidResponse
        }
        return directive
    }

    static func decodeTaskState(_ data: Data, observedAt: Date) throws
        -> DocketTaskStateObservation {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            guard let date = Self.iso8601.date(from: value) ?? Self.iso8601Fractional
                .date(from: value)
            else { throw DocketClientError.invalidResponse }
            return date
        }
        let wire = try decoder.decode(DocketTaskStateWire.self, from: data)
        return .init(
            taskID: wire.id,
            stateType: wire.stateType,
            archivedAt: wire.archivedAt,
            observedAt: observedAt
        )
    }

    private static func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DocketClientError.invalidResponse
        }
        return object
    }

    private static let iso8601 = ISO8601DateFormatter()
    private static let iso8601Fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private struct DocketTaskStateWire: Decodable {
        let id: String
        let stateType: String
        let archivedAt: Date?
    }
}

nonisolated protocol DocketMCPTransporting: Sendable {
    func readTimeGoalCategories(accessToken: String) async throws -> DocketTimeCategories
    func readTimeGoalProgress(
        _ query: DocketTimeGoalQuery,
        accessToken: String
    ) async throws -> DocketTimeGoalProgress
    func readActiveWork(accessToken: String) async throws -> DocketActiveWork
    func readTaskState(
        organizationID: String,
        taskID: String,
        accessToken: String
    ) async throws -> DocketTaskStateObservation
    func reviewDestination(
        _ input: DocketDestinationReviewInput,
        accessToken: String
    ) async throws -> DocketDestinationReview
    func readDirective(accessToken: String) async throws -> DocketDirective
    func acknowledgeDirective(
        _ acknowledgment: DocketDirectiveAcknowledgment,
        accessToken: String
    ) async throws
    func resetSession() async
}

extension DocketMCPTransporting {
    func readTimeGoalCategories(accessToken _: String) async throws -> DocketTimeCategories {
        throw DocketClientError.unavailable
    }

    func readTimeGoalProgress(
        _: DocketTimeGoalQuery,
        accessToken _: String
    ) async throws -> DocketTimeGoalProgress {
        throw DocketClientError.unavailable
    }

    func readDirective(accessToken _: String) async throws -> DocketDirective {
        throw DocketClientError.unavailable
    }

    func acknowledgeDirective(
        _: DocketDirectiveAcknowledgment,
        accessToken _: String
    ) async throws {
        throw DocketClientError.unavailable
    }

    func resetSession() async {}
}
