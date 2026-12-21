import Foundation

/// Calls a local or HTTPS OpenAI-compatible chat completions endpoint to judge
/// whether an environment change belongs to the running work block.
///
/// This backs Macs where Apple Intelligence is unavailable and the owner has
/// explicitly configured an endpoint. Any transport error, non-200 status or
/// malformed verdict throws ``WorkBlockModelJudgeError/unavailable`` so
/// ``WorkBlockJudge`` fails closed.
public nonisolated struct OpenAICompatibleWorkBlockJudge: WorkBlockModelJudge {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static let defaultEndpointKey = "curfew.workBlockJudgeEndpointURL"
    public static let defaultModelKey = "curfew.workBlockJudgeModel"
    public static let defaultAPIKeyKey = "curfew.workBlockJudgeAPIKey"
    public static let endpointEnvKey = "CURFEW_WORK_BLOCK_JUDGE_URL"
    public static let modelEnvKey = "CURFEW_WORK_BLOCK_JUDGE_MODEL"
    public static let apiKeyEnvKey = "CURFEW_WORK_BLOCK_JUDGE_API_KEY"
    public static let maxReasonLength = 200

    public let endpointURL: URL
    public let model: String
    private let apiKey: String?
    private let transport: Transport

    /// Returns `nil` for insecure non-loopback HTTP URLs or URLs without a host.
    public init?(
        endpointURL: URL,
        model: String,
        apiKey: String? = nil,
        transport: @escaping Transport = { request in
            try await URLSession.shared.data(for: request)
        }
    ) {
        guard Self.isAllowedEndpoint(endpointURL) else { return nil }
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else { return nil }
        self.endpointURL = Self.completionsURL(from: endpointURL)
        self.model = trimmedModel
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = (trimmedKey?.isEmpty == false) ? trimmedKey : nil
        self.transport = transport
    }

    public static func isAllowedEndpoint(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty
        else { return false }
        if scheme == "https" { return true }
        if scheme == "http" {
            return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
        }
        return false
    }

    static func completionsURL(from url: URL) -> URL {
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix("v1/chat/completions") || path.hasSuffix("chat/completions") {
            return url
        }
        if path.hasSuffix("v1") {
            return url.appendingPathComponent("chat").appendingPathComponent("completions")
        }
        return url
            .appendingPathComponent("v1")
            .appendingPathComponent("chat")
            .appendingPathComponent("completions")
    }

    public func judge(_ change: EnvironmentChange, input: WorkBlockJudgeInput) async throws
        -> WorkBlockModelAnswer {
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let body = RequestBody(
            model: model,
            messages: [
                .init(role: "system", content: Self.instructions(for: input)),
                .init(role: "user", content: Self.prompt(for: change))
            ],
            temperature: 0.0,
            maxTokens: 256
        )
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw WorkBlockModelJudgeError.unavailable
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw WorkBlockModelJudgeError.unavailable
        }
        return try Self.parseResponse(data)
    }

    public static func instructions(for input: WorkBlockJudgeInput) -> String {
        var lines = [
            "You keep one person on their planned work during a focus block.",
            "Decide whether the app, window or web page they just opened helps with that work.",
            "Allow it only when it plainly helps with the work below. Block everything else,",
            "including news, social media, video, shopping and games, unless the work names them.",
            "Return ONLY a JSON object with keys: decision (\"allow\" or \"block\"),",
            "reason (under 12 plain words naming the work), and",
            "scope (\"exact\", \"host\", or \"app\").",
            "",
            "The planned work:"
        ]
        for context in input.contexts {
            lines.append("- Title: \(context.title)")
            if !context.details.isEmpty {
                lines.append("  Details: \(context.details.prefix(2000))")
            }
            let apps = context.requiredApps.union(input.allowList.applicationBundleIDs)
            if !apps.isEmpty {
                lines.append("  Apps it uses: \(apps.sorted().joined(separator: ", "))")
            }
            let sites = context.requiredSites.union(input.allowList.webScopes)
            if !sites.isEmpty {
                let hosts = sites.map { $0.origin + ($0.path ?? "") }.sorted()
                lines.append("  Sites it uses: \(hosts.joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func prompt(for change: EnvironmentChange) -> String {
        var lines = ["They just opened:", "- App: \(change.appName) (\(change.bundleID))"]
        if let windowTitle = change.windowTitle, !windowTitle.isEmpty {
            lines.append("- Window: \(windowTitle)")
        }
        if let url = change.url { lines.append("- Web page: \(url)") }
        if let tabTitle = change.tabTitle, !tabTitle.isEmpty {
            lines.append("- Page title: \(tabTitle)")
        }
        if change.kind == .chromeProfile {
            lines.append("- They switched to a different Chrome profile.")
        }
        return lines.joined(separator: "\n")
    }

    static func parseResponse(_ data: Data) throws -> WorkBlockModelAnswer {
        guard let envelope = try? JSONDecoder().decode(ResponseEnvelope.self, from: data),
              let rawContent = envelope.choices.first?.message.content
        else {
            throw WorkBlockModelJudgeError.unavailable
        }
        let cleaned = stripOuterFence(stripThinking(rawContent))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payloadData = cleaned.data(using: .utf8),
              let parsed = try? JSONDecoder().decode(VerdictPayload.self, from: payloadData),
              let decision = WorkBlockVerdict.Decision(rawValue: parsed.decision),
              let scope = WorkBlockVerdict.CacheScope(rawValue: parsed.scope)
        else {
            throw WorkBlockModelJudgeError.unavailable
        }
        let reason = String(
            parsed.reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxReasonLength)
        )
        guard !reason.isEmpty else {
            throw WorkBlockModelJudgeError.unavailable
        }
        return WorkBlockModelAnswer(decision: decision, reason: reason, cacheScope: scope)
    }

    private static func stripThinking(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<think>.*?</think>\\s*",
            options: [.dotMatchesLineSeparators]
        ) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    private static func stripOuterFence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```"), trimmed.hasSuffix("```"), trimmed.count >= 6 else {
            return trimmed
        }
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count >= 2 else { return trimmed }
        return lines.dropFirst().dropLast().joined(separator: "\n")
    }

    private struct RequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }

        let model: String
        let messages: [Message]
        let temperature: Double
        let maxTokens: Int

        enum CodingKeys: String, CodingKey {
            case model
            case messages
            case temperature
            case maxTokens = "max_tokens"
        }
    }

    private struct ResponseEnvelope: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }

            let message: Message
        }

        let choices: [Choice]
    }

    private struct VerdictPayload: Decodable {
        let decision: String
        let reason: String
        let scope: String
    }
}
