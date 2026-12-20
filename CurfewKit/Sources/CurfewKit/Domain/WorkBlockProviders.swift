import Foundation

/// One report from a work-block provider, as `schemas/work-block-provider.json`
/// in curfew-protocols 0.0.18 defines it. Scripts, agents and local apps all
/// send this shape.
public nonisolated struct WorkBlockProviderEvent: Equatable, Sendable {
    public static let schemaVersion = "work-block-provider/1"

    public nonisolated enum Kind: String, Sendable {
        case started
        case extended
        case contextUpdated = "context_updated"
        case ended
        case health
    }

    public let kind: Kind
    public let provider: String
    public let observedAt: Date
    public let key: String?
    public let start: Date?
    public let plannedEnd: Date?
    public let context: WorkBlockContext?
    public let healthy: Bool?

    public init(
        kind: Kind,
        provider: String,
        observedAt: Date,
        key: String? = nil,
        start: Date? = nil,
        plannedEnd: Date? = nil,
        context: WorkBlockContext? = nil,
        healthy: Bool? = nil
    ) {
        self.kind = kind
        self.provider = provider
        self.observedAt = observedAt
        self.key = key
        self.start = start
        self.plannedEnd = plannedEnd
        self.context = context
        self.healthy = healthy
    }

    /// The engine key: providers share one source, so the provider's ID keeps
    /// two providers' keys apart.
    public var engineKey: String? {
        key.map { "\(provider)/\($0)" }
    }

    private static let allowedKeys: Set<String> = [
        "schemaVersion", "type", "provider", "observedAt", "key", "start", "plannedEnd",
        "context", "healthy"
    ]

    /// Reads one event exactly as the schema allows, and refuses anything else.
    public static func decodeWire(_ data: Data) throws -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: allowedKeys),
              object["schemaVersion"] as? String == schemaVersion,
              let kind = (object["type"] as? String).flatMap(Kind.init(rawValue:)),
              let provider = object["provider"] as? String, isValidProviderID(provider),
              let observedAt = (object["observedAt"] as? String)
                  .flatMap(WorkBlockStartRequest.parseInstant)
        else { throw WorkBlockProviderError.malformedEvent }
        let key = try optionalKey(object["key"])
        let start = try optionalInstant(object["start"])
        let plannedEnd = try optionalInstant(object["plannedEnd"])
        let context = try object["context"].map(WorkBlockProviderWire.context(from:))
        let healthy = try object["healthy"].map { value -> Bool in
            guard let bool = value as? Bool else { throw WorkBlockProviderError.malformedEvent }
            return bool
        }
        let event = Self(
            kind: kind, provider: provider, observedAt: observedAt, key: key, start: start,
            plannedEnd: plannedEnd, context: context, healthy: healthy
        )
        guard event.hasRequiredFields else { throw WorkBlockProviderError.malformedEvent }
        return event
    }

    var hasRequiredFields: Bool {
        switch kind {
        case .started: key != nil && start != nil && context != nil
        case .extended: key != nil && plannedEnd != nil
        case .contextUpdated: key != nil && context != nil
        case .ended: key != nil
        case .health: healthy != nil
        }
    }

    public static func isValidProviderID(_ value: String) -> Bool {
        value.range(of: "^[a-z0-9][a-z0-9.-]{0,62}$", options: .regularExpression) != nil
    }

    private static func optionalKey(_ value: Any?) throws -> String? {
        guard let value else { return nil }
        guard let key = value as? String, (1 ... 200).contains(key.count) else {
            throw WorkBlockProviderError.malformedEvent
        }
        return key
    }

    private static func optionalInstant(_ value: Any?) throws -> Date? {
        guard let value else { return nil }
        guard let date = (value as? String).flatMap(WorkBlockStartRequest.parseInstant) else {
            throw WorkBlockProviderError.malformedEvent
        }
        return date
    }
}

public nonisolated enum WorkBlockProviderError: Error, Equatable, Sendable {
    case malformedEvent
    case malformedManifest
}

/// The shared schema's context shape, which names apps by platform and sites by host.
nonisolated enum WorkBlockProviderWire {
    static func context(from value: Any) throws -> WorkBlockContext {
        guard let object = value as? [String: Any],
              Set(object.keys).isSubset(of: [
                  "title", "details", "requiredApps", "requiredSites", "chromeProfile"
              ]),
              let title = object["title"] as? String, (1 ... 200).contains(title.count)
        else { throw WorkBlockProviderError.malformedEvent }
        let details = (object["details"] as? String) ?? ""
        guard details.count <= 4000 else { throw WorkBlockProviderError.malformedEvent }
        let apps = try ((object["requiredApps"] as? [[String: Any]]) ?? []).compactMap { app in
            guard let id = app["id"] as? String, let platform = app["platform"] as? String else {
                throw WorkBlockProviderError.malformedEvent
            }
            return platform == "macos" ? id : nil
        }
        let sites = try ((object["requiredSites"] as? [[String: Any]]) ?? []).map { site in
            guard let host = site["host"] as? String,
                  let scope = scope(host: host, pathPrefix: site["pathPrefix"] as? String)
            else { throw WorkBlockProviderError.malformedEvent }
            return scope
        }
        return WorkBlockContext(
            title: title,
            details: details,
            requiredApps: Set(apps),
            requiredSites: Set(sites)
        )
    }

    /// The schema allows a host and, optionally, a path. Curfew's sites are
    /// HTTPS origins, which is how every work site a provider names is served.
    private static func scope(host: String, pathPrefix: String?) -> BrowserDestinationScope? {
        let origin = "https://\(host.lowercased())"
        if let pathPrefix {
            return try? BrowserDestinationScope.validatedPathPrefix(
                origin: origin,
                path: pathPrefix
            )
        }
        return try? BrowserDestinationScope.validatedOrigin(origin)
    }
}

/// Splits a plugin's standard output into events, one JSON object per line.
/// A line that is not a valid event is skipped and counted, so one bad line
/// never stops a plugin's later reports.
public nonisolated struct WorkBlockProviderLineReader: Sendable {
    public static let maximumLineBytes = 64 * 1024

    private var buffer = Data()
    public private(set) var rejectedLines = 0
    private let provider: String

    /// Only events that name this provider are accepted, so a plugin cannot
    /// speak for Docket or another plugin.
    public init(provider: String) {
        self.provider = provider
    }

    public mutating func append(_ data: Data) -> [WorkBlockProviderEvent] {
        buffer.append(data)
        var events: [WorkBlockProviderEvent] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex ..< newline]
            buffer.removeSubrange(buffer.startIndex ... newline)
            guard !line.allSatisfy({ $0 == 0x20 || $0 == 0x0D }) else { continue }
            if let event = try? WorkBlockProviderEvent.decodeWire(Data(line)),
               event.provider == provider {
                events.append(event)
            } else {
                rejectedLines += 1
            }
        }
        if buffer.count > Self.maximumLineBytes {
            buffer.removeAll()
            rejectedLines += 1
        }
        return events
    }
}

/// The `plugin.json` that describes one user-defined provider.
public nonisolated struct WorkBlockPluginManifest: Equatable, Sendable {
    public static let schemaVersion = "work-block-plugin/1"

    public nonisolated enum Kind: String, Sendable {
        case script
        case agent
        case callback
        case webhook
    }

    public let id: String
    public let name: String
    public let kind: Kind
    public let command: String?
    public let arguments: [String]

    public init(id: String, name: String, kind: Kind, command: String?, arguments: [String] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.command = command
        self.arguments = arguments
    }

    /// Whether Curfew runs this plugin as a command and reads its output.
    public var runsCommand: Bool {
        kind == .script || kind == .agent
    }

    public static func decode(_ data: Data) throws -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: [
                  "schemaVersion", "id", "name", "kind", "command", "arguments"
              ]),
              object["schemaVersion"] as? String == schemaVersion,
              let id = object["id"] as? String, WorkBlockProviderEvent.isValidProviderID(id),
              let name = object["name"] as? String, (1 ... 80).contains(name.count),
              let kind = (object["kind"] as? String).flatMap(Kind.init(rawValue:))
        else { throw WorkBlockProviderError.malformedManifest }
        let command = object["command"] as? String
        let arguments = (object["arguments"] as? [String]) ?? []
        guard object["command"] == nil || command.map({ (1 ... 1024).contains($0.count) }) == true,
              object["arguments"] == nil || object["arguments"] is [String],
              arguments.count <= 32
        else { throw WorkBlockProviderError.malformedManifest }
        let manifest = Self(id: id, name: name, kind: kind, command: command, arguments: arguments)
        guard !manifest.runsCommand || command != nil else {
            throw WorkBlockProviderError.malformedManifest
        }
        return manifest
    }

    /// Every valid manifest under `directory`, one folder per plugin. A
    /// folder whose `plugin.json` is missing or invalid is skipped, and a
    /// folder must carry the plugin's own ID so one plugin cannot shadow another.
    public static func discover(in directory: URL, fileManager: FileManager = .default) -> [Self] {
        guard let folders = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("plugin.json")),
                  let manifest = try? decode(data),
                  manifest.id == folder.lastPathComponent
            else { return nil }
            return manifest
        }
        .sorted { $0.id < $1.id }
    }
}

public extension WorkBlockEngine {
    /// Applies one provider event. Providers share the `hook` source, and the
    /// engine's own rules still hold: a block only grows, and a provider ends
    /// only a block that never promised an end.
    @discardableResult
    mutating func apply(
        _ event: WorkBlockProviderEvent,
        allowList: WorkBlockAllowList = .init(),
        source: WorkBlockSource = .hook
    ) -> Bool {
        // Untrusted hook plugins share one source and keep provider-prefixed keys;
        // first-party callers like Docket pass their own source explicitly.
        let resolvedKey = source == .hook ? event.engineKey : event.key
        switch event.kind {
        case .health:
            if event.healthy == true { markHealthy(source) } else { markUnhealthy(source) }
            return true
        case .started:
            guard let key = resolvedKey, let start = event.start,
                  let context = event.context else { return false }
            return submit(WorkBlockObservation(
                source: source, key: key, title: context.title, start: start,
                plannedEnd: event.plannedEnd, allowList: allowList, context: context,
                observedAt: event.observedAt
            ))
        case .extended, .contextUpdated:
            guard let key = resolvedKey,
                  let block = blocks.first(where: {
                      $0.source == source && $0.key == key && !$0.hasEnded
                  }) else { return false }
            let context = event.context ?? block.context
            return submit(WorkBlockObservation(
                source: source, key: key, title: context.title, start: block.start,
                plannedEnd: event.plannedEnd ?? block.plannedEnd,
                allowList: block.allowList, context: context, observedAt: event.observedAt
            ))
        case .ended:
            guard let key = resolvedKey else { return false }
            return end(source: source, key: key, observedAt: event.observedAt)
        }
    }
}
