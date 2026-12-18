import ArgumentParser
import CurfewKit
import Foundation

/// Shows which sites task-based browser enforcement allows.
///
/// Saved destination mappings come from the browser integration settings.
/// The live policy is the snapshot the app last handed the Chrome extension,
/// so it reflects the Docket task and grants the reducer settled on rather
/// than a recomputation that could disagree with the browser.
struct WorkPolicyCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "policy",
        abstract: "Show the browser work policy: mappings, current task, and allowed sites."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        let settingsStore = BrowserIntegrationSettingsStore()
        let nativeStore = BrowserNativeStore()
        if options.json {
            try CLIOutput.printJSON(Self.object(
                settingsStore: settingsStore, nativeStore: nativeStore, now: Date()
            ))
        } else {
            try CLIText.print(
                Self.formatPlain(
                    settingsStore: settingsStore,
                    nativeStore: nativeStore,
                    now: Date()
                ),
                title: "Browser work policy",
                options: options,
                page: true
            )
        }
    }

    static func object(
        settingsStore: BrowserIntegrationSettingsStore,
        nativeStore: BrowserNativeStore,
        now: Date
    ) throws -> [String: Any] {
        let settings = settingsStore.load()
        let policy = try livePolicy(nativeStore)
        return [
            "enforcement_enabled": settings.enforcementEnabled,
            "setup_complete": settings.setupIsComplete,
            "mappings": settings.mappings.map(mappingObject),
            "active": policy.map { activeObject($0, now: now) } ?? NSNull()
        ]
    }

    static func formatPlain(
        settingsStore: BrowserIntegrationSettingsStore,
        nativeStore: BrowserNativeStore,
        now: Date
    ) throws -> String {
        let settings = settingsStore.load()
        let state = settings.enforcementEnabled ? "on" : "off"
        var lines = [
            "Browser enforcement: \(state)" +
                (settings.setupIsComplete ? "" : " (setup incomplete)")
        ]
        if settings.mappings.isEmpty {
            lines.append("Mappings: none")
        } else {
            lines.append("Mappings:")
            for mapping in settings.mappings {
                let selector = selectorParts(mapping.selector)
                lines.append("  \(selector.kind) \(selector.id) -> \(scopeText(mapping.scope))")
            }
        }
        guard let policy = try livePolicy(nativeStore) else {
            lines.append("Current task: none")
            return lines.joined(separator: "\n")
        }
        lines.append("Current task: \(policy.task.title) (\(policy.tracking.rawValue))")
        lines.append("Allowed:")
        lines += sortedScopes(policy.scopes).map { "  \(scopeText($0))" }
        let grants = policy.grants.filter { $0.expiresAt > now }
        if !grants.isEmpty {
            lines.append("Granted:")
            let iso = ISO8601DateFormatter()
            lines += grants.map {
                "  \(scopeText($0.scope)) until \(iso.string(from: $0.expiresAt))"
            }
        }
        if let breakEnds = policy.breakEndsAt, breakEnds > now {
            lines.append("Break until \(ISO8601DateFormatter().string(from: breakEnds))")
        }
        if !policy.connectionIsHealthy {
            lines.append("Docket connection: unavailable")
        }
        return lines.joined(separator: "\n")
    }

    private static func livePolicy(_ store: BrowserNativeStore) throws -> BrowserPolicySnapshot? {
        guard try store.isActive() else { return nil }
        return try store.readPolicy()?.policy
    }

    private static func activeObject(_ policy: BrowserPolicySnapshot, now: Date) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        var object: [String: Any] = [
            "session_id": policy.sessionID.uuidString,
            "task": ["id": policy.task.id, "title": policy.task.title],
            "tracking": policy.tracking.rawValue,
            "allowed": sortedScopes(policy.scopes).map(scopeObject),
            "grants": policy.grants.filter { $0.expiresAt > now }.map { grant in
                [
                    "scope": scopeObject(grant.scope),
                    "expires_at": iso.string(from: grant.expiresAt)
                ] as [String: Any]
            },
            "connection_healthy": policy.connectionIsHealthy,
            "generated_at": iso.string(from: policy.generatedAt)
        ]
        if let breakEnds = policy.breakEndsAt {
            object["break_ends_at"] = iso.string(from: breakEnds)
        }
        return object
    }

    private static func mappingObject(_ mapping: WorkDestinationMapping) -> [String: Any] {
        let selector = selectorParts(mapping.selector)
        return [
            "id": mapping.id,
            "selector": ["kind": selector.kind, "id": selector.id],
            "scope": scopeObject(mapping.scope)
        ]
    }

    private static func selectorParts(
        _ selector: WorkDestinationSelector
    ) -> (kind: String, id: String) {
        switch selector {
        case .task(let id): ("task", id)
        case .project(let id): ("project", id)
        case .label(let id): ("label", id)
        }
    }

    private static func scopeObject(_ scope: BrowserDestinationScope) -> [String: String] {
        var object = ["kind": scope.kind.rawValue, "origin": scope.origin]
        if let path = scope.path {
            object["path"] = path
        }
        return object
    }

    private static func scopeText(_ scope: BrowserDestinationScope) -> String {
        scope.origin + (scope.path ?? "")
    }

    private static func sortedScopes(
        _ scopes: Set<BrowserDestinationScope>
    ) -> [BrowserDestinationScope] {
        scopes.sorted { scopeText($0) < scopeText($1) }
    }
}
