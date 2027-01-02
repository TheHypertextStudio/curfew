import CurfewKit
import Foundation

// swiftlint:disable:next type_body_length
actor DocketMCPHTTPTransport: DocketMCPTransporting {
    private let endpoint: URL
    private let session: URLSession
    private let ownsSession: Bool
    private var sessionID: String?
    private var requestID = 0
    private var initializationIsInProgress = false
    private var initializationWaiters: [CheckedContinuation<String, any Error>] = []

    init(
        endpoint: URL = DocketServiceEndpoints.current.mcpResource,
        session: URLSession? = nil
    ) {
        self.endpoint = endpoint
        self.ownsSession = session == nil
        self.session = session ?? URLSession(configuration: .ephemeral)
    }

    deinit {
        if ownsSession {
            session.invalidateAndCancel()
        }
    }

    func resetSession() {
        sessionID = nil
    }

    func readActiveWork(accessToken: String) async throws -> DocketActiveWork {
        let result = try await call(
            method: "resources/read",
            parameters: ["uri": "docket://hub/active-work"],
            accessToken: accessToken
        )
        return try DocketMCPWire.decodeActiveWork(resourceText(from: result))
    }

    func readDirective(accessToken: String) async throws -> DocketDirective {
        let result = try await call(
            method: "resources/read",
            parameters: ["uri": "docket://hub/directive"],
            accessToken: accessToken
        )
        return try DocketMCPWire.decodeDirective(resourceText(from: result))
    }

    func acknowledgeDirective(
        _ acknowledgment: DocketDirectiveAcknowledgment,
        accessToken: String
    ) async throws {
        let arguments = try jsonObject(JSONEncoder().encode(acknowledgment))
        let result = try await call(
            method: "tools/call",
            parameters: [
                "name": "acknowledge_directive",
                "arguments": arguments
            ],
            accessToken: accessToken
        )
        if result["isError"] as? Bool == true {
            throw DocketClientError.unavailable
        }
    }

    func readTaskState(
        organizationID: String,
        taskID: String,
        accessToken: String
    ) async throws -> DocketTaskStateObservation {
        let result = try await call(
            method: "resources/read",
            parameters: ["uri": "docket://\(organizationID)/task/\(taskID)"],
            accessToken: accessToken
        )
        return try DocketMCPWire.decodeTaskState(resourceText(from: result), observedAt: Date())
    }

    func reviewDestination(
        _ input: DocketDestinationReviewInput,
        accessToken: String
    ) async throws -> DocketDestinationReview {
        let inputData = try JSONEncoder().encode(input)
        let arguments = try jsonObject(inputData)
        let result = try await call(
            method: "tools/call",
            parameters: [
                "name": "review_work_destination",
                "arguments": arguments
            ],
            accessToken: accessToken
        )
        if result["isError"] as? Bool == true {
            throw DocketClientError.unavailable
        }
        if let structured = result["structuredContent"] as? [String: Any] {
            return try DocketMCPWire
                .decodeReview(JSONSerialization.data(withJSONObject: structured))
        }
        return try DocketMCPWire.decodeReview(toolText(from: result))
    }

    func readTimeGoalProgress(
        _ query: DocketTimeGoalQuery,
        accessToken: String
    ) async throws -> DocketTimeGoalProgress {
        let arguments = try jsonObject(JSONEncoder().encode(query))
        let result = try await call(
            method: "tools/call",
            parameters: ["name": "time_goal_progress", "arguments": arguments],
            accessToken: accessToken
        )
        guard result["isError"] as? Bool != true else { throw DocketClientError.unavailable }
        let data: Data = if let structured = result["structuredContent"] as? [String: Any] {
            try JSONSerialization.data(withJSONObject: structured)
        } else {
            try toolText(from: result)
        }
        return try DocketTimeGoalProgress.decode(
            data, targetMilliseconds: query.targetMilliseconds, now: Date()
        )
    }

    func readTimeGoalCategories(accessToken: String) async throws -> DocketTimeCategories {
        let result = try await call(
            method: "tools/call",
            parameters: ["name": "time_goal_categories", "arguments": [String: String]()],
            accessToken: accessToken
        )
        guard result["isError"] as? Bool != true else { throw DocketClientError.unavailable }
        let data: Data = if let structured = result["structuredContent"] as? [String: Any] {
            try JSONSerialization.data(withJSONObject: structured)
        } else {
            try toolText(from: result)
        }
        return try DocketTimeCategories.decode(data)
    }

    private func call(
        method: String,
        parameters: [String: Any],
        accessToken: String
    ) async throws -> [String: Any] {
        do {
            return try await callOnce(
                method: method,
                parameters: parameters,
                accessToken: accessToken
            )
        } catch DocketClientError.staleSession {
            sessionID = nil
            return try await callOnce(
                method: method,
                parameters: parameters,
                accessToken: accessToken
            )
        }
    }

    private func callOnce(
        method: String,
        parameters: [String: Any],
        accessToken: String
    ) async throws -> [String: Any] {
        let establishedSession = try await establishSession(accessToken: accessToken)
        let response = try await post(
            method: method,
            parameters: parameters,
            accessToken: accessToken,
            sessionID: establishedSession
        )
        guard let result = response.result else { throw DocketClientError.invalidResponse }
        return result
    }

    private func post(
        method: String,
        parameters: [String: Any],
        accessToken: String,
        sessionID: String?
    ) async throws -> (result: [String: Any]?, sessionID: String?) {
        requestID += 1
        let expectedRequestID = requestID
        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": expectedRequestID,
            "method": method,
            "params": parameters
        ]
        let (data, http) = try await send(body, accessToken: accessToken, sessionID: sessionID)
        let payload = try Self.responsePayload(data, response: http)
        let envelope = try jsonObject(payload)
        guard envelope["jsonrpc"] as? String == "2.0",
              envelope["error"] == nil,
              (envelope["id"] as? NSNumber)?.intValue == expectedRequestID
        else { throw DocketClientError.invalidResponse }
        return (
            envelope["result"] as? [String: Any],
            http.value(forHTTPHeaderField: "Mcp-Session-Id")
        )
    }

    private func establishSession(accessToken: String) async throws -> String {
        if let sessionID {
            return sessionID
        }
        if initializationIsInProgress {
            return try await withCheckedThrowingContinuation { continuation in
                initializationWaiters.append(continuation)
            }
        }

        initializationIsInProgress = true
        do {
            let initialized = try await post(
                method: "initialize",
                parameters: [
                    "protocolVersion": Self.protocolVersion,
                    "capabilities": [:] as [String: Any],
                    "clientInfo": ["name": "Curfew", "version": "1"]
                ],
                accessToken: accessToken,
                sessionID: nil
            )
            guard initialized.result?["protocolVersion"] as? String == Self.protocolVersion,
                  let establishedSession = initialized.sessionID
            else { throw DocketClientError.invalidResponse }
            _ = try await postNotification(
                method: "notifications/initialized",
                accessToken: accessToken,
                sessionID: establishedSession
            )
            sessionID = establishedSession
            finishInitialization(with: .success(establishedSession))
            return establishedSession
        } catch {
            finishInitialization(with: .failure(error))
            throw error
        }
    }

    private func finishInitialization(with result: Result<String, any Error>) {
        initializationIsInProgress = false
        let waiters = initializationWaiters
        initializationWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(with: result)
        }
    }

    private func postNotification(
        method: String,
        accessToken: String,
        sessionID: String
    ) async throws -> HTTPURLResponse {
        let body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        return try await send(body, accessToken: accessToken, sessionID: sessionID).1
    }

    private func send(
        _ body: [String: Any],
        accessToken: String,
        sessionID: String?
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DocketClientError.invalidResponse
        }
        if http.statusCode == 401 {
            throw DocketClientError.unauthorized
        }
        if sessionID != nil, http.statusCode == 404 || http.statusCode == 410 {
            throw DocketClientError.staleSession
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw DocketClientError.unavailable
        }
        guard data.count <= Self.maximumMCPResponseBytes else {
            throw DocketClientError.invalidResponse
        }
        return (data, http)
    }

    private func resourceText(from result: [String: Any]) throws -> Data {
        guard let contents = result["contents"] as? [[String: Any]],
              let text = contents.first?["text"] as? String
        else { throw DocketClientError.invalidResponse }
        return Data(text.utf8)
    }

    private func toolText(from result: [String: Any]) throws -> Data {
        guard let contents = result["content"] as? [[String: Any]],
              let text = contents.first?["text"] as? String
        else { throw DocketClientError.invalidResponse }
        return Data(text.utf8)
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DocketClientError.invalidResponse
        }
        return result
    }

    private nonisolated static func responsePayload(
        _ data: Data,
        response: HTTPURLResponse
    ) throws -> Data {
        guard response.value(forHTTPHeaderField: "Content-Type")?
            .lowercased().contains("text/event-stream") == true
        else { return data }
        guard let text = String(data: data, encoding: .utf8) else {
            throw DocketClientError.invalidResponse
        }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let events = normalized.components(separatedBy: "\n\n").filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard events.count == 1 else { throw DocketClientError.invalidResponse }
        let lines = events[0].split(separator: "\n", omittingEmptySubsequences: false)
        let eventLines = lines.filter { $0.hasPrefix("event:") }
        let dataLines = lines.filter { $0.hasPrefix("data:") }
        guard eventLines.count == 1,
              eventLines[0].dropFirst("event:".count).trimmingCharacters(in: .whitespaces) ==
              "message",
              dataLines.count == 1
        else { throw DocketClientError.invalidResponse }
        let payload = dataLines[0].dropFirst("data:".count)
            .trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty else { throw DocketClientError.invalidResponse }
        return Data(payload.utf8)
    }

    /// Docket's browser-policy messages are small. One MiB leaves room for task
    /// context growth while bounding authenticated JSON and SSE parsing.
    private static let maximumMCPResponseBytes = 1024 * 1024
    private static let protocolVersion = "2025-11-25"
}
