import CurfewKit
import Foundation
#if canImport(FoundationModels)
    import FoundationModels
#endif

/// The Mac's on-device model for work-block verdicts.
///
/// Prefers Apple Intelligence when available. On Macs without it, falls back
/// to an explicitly configured HTTPS or loopback OpenAI-compatible endpoint.
/// Returns `nil` when neither is available, and the judge then blocks anything
/// outside the block's own apps and sites.
enum FoundationModelsWorkBlockJudge {
    static func make() -> (any WorkBlockModelJudge)? {
        #if canImport(FoundationModels)
            if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
                return AppleWorkBlockModelJudge()
            }
        #endif
        return makeFallback()
    }

    static func makeFallback(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> (any WorkBlockModelJudge)? {
        let rawURL = environment[OpenAICompatibleWorkBlockJudge.endpointEnvKey]
            ?? defaults.string(forKey: OpenAICompatibleWorkBlockJudge.defaultEndpointKey)
        guard let rawURL,
              let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        let model = environment[OpenAICompatibleWorkBlockJudge.modelEnvKey]
            ?? defaults.string(forKey: OpenAICompatibleWorkBlockJudge.defaultModelKey)
            ?? "default"
        let apiKey = environment[OpenAICompatibleWorkBlockJudge.apiKeyEnvKey]
            ?? defaults.string(forKey: OpenAICompatibleWorkBlockJudge.defaultAPIKeyKey)
        return OpenAICompatibleWorkBlockJudge(endpointURL: url, model: model, apiKey: apiKey)
    }

    /// The instructions name every running block's title, details, apps and
    /// sites, so the model judges against the work itself and not a category.
    static func instructions(for input: WorkBlockJudgeInput) -> String {
        var lines = [
            "You keep one person on their planned work during a focus block.",
            "Decide whether the app, window or web page they just opened helps with that work.",
            "Allow it only when it plainly helps with the work below. Block everything else,",
            "including news, social media, video, shopping and games, unless the work names them.",
            "Give a short reason in plain words that names the work, under 12 words.",
            "Choose the scope the verdict should cover: exact for this page or window only,",
            "host for the whole website, app for the whole app.",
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

    static func prompt(for change: EnvironmentChange) -> String {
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
}

#if canImport(FoundationModels)
    @available(macOS 26.0, *)
    @Generable
    struct GeneratedWorkBlockVerdict {
        @Generable
        enum Decision: String {
            case allow
            case block
        }

        @Generable
        enum Scope: String {
            case exact
            case host
            case app
        }

        @Guide(description: "Whether the change helps with the planned work")
        var decision: Decision
        @Guide(description: "Under 12 plain words that name the work")
        var reason: String
        @Guide(description: "How widely this verdict applies")
        var scope: Scope
    }

    @available(macOS 26.0, *)
    struct AppleWorkBlockModelJudge: WorkBlockModelJudge {
        func judge(_ change: EnvironmentChange, input: WorkBlockJudgeInput) async throws
            -> WorkBlockModelAnswer {
            guard SystemLanguageModel.default.isAvailable else {
                throw WorkBlockModelJudgeError.unavailable
            }
            let session = LanguageModelSession(
                instructions: FoundationModelsWorkBlockJudge.instructions(for: input)
            )
            let response = try await session.respond(
                to: FoundationModelsWorkBlockJudge.prompt(for: change),
                generating: GeneratedWorkBlockVerdict.self
            )
            let verdict = response.content
            return WorkBlockModelAnswer(
                decision: verdict.decision == .allow ? .allow : .block,
                reason: verdict.reason,
                cacheScope: WorkBlockVerdict.CacheScope(rawValue: verdict.scope.rawValue) ?? .exact
            )
        }
    }
#endif
