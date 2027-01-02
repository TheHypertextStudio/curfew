import Foundation

/// One planned item surfaced by a daily-plan gate provider during Sunrise.
public struct SunrisePlanItem: Codable, Equatable, Sendable {
    public let title: String

    public init(title: String) {
        self.title = title
    }
}

/// Errors produced when decoding a `sunrise-gate/1` snapshot or plugin manifest.
public enum SunrisePlanGateError: Error, Equatable, Sendable {
    case malformedSnapshot
    case malformedManifest
}

/// One validated status report from an external daily-plan gate provider.
public struct SunrisePlanGateSnapshot: Equatable, Sendable {
    public static let schemaVersion = "sunrise-gate/1"
    public static let maximumItems = 20

    public enum GateState: String, Codable, Equatable, Sendable {
        case open
        case holding
    }

    public let gateID: String
    public let providerName: String
    public let state: GateState
    public let summary: String
    public let items: [SunrisePlanItem]
    public let actionTitle: String?
    public let actionURL: URL?
    public let observedAt: Date

    public init(
        gateID: String,
        providerName: String,
        state: GateState,
        summary: String = "",
        items: [SunrisePlanItem] = [],
        actionTitle: String? = nil,
        actionURL: URL? = nil,
        observedAt: Date = Date()
    ) {
        self.gateID = gateID
        self.providerName = providerName
        self.state = state
        self.summary = summary
        self.items = items
        self.actionTitle = actionTitle
        self.actionURL = actionURL
        self.observedAt = observedAt
    }

    public var isOpen: Bool {
        state == .open
    }

    private static let allowedKeys: Set<String> = [
        "schemaVersion", "gateID", "providerName", "state",
        "summary", "items", "actionTitle", "actionURL"
    ]

    /// Decodes a `sunrise-gate/1` wire payload and rejects unknown versions or unsafe URLs.
    public static func decodeWire(_ data: Data, observedAt: Date = Date()) throws -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: allowedKeys),
              object["schemaVersion"] as? String == schemaVersion,
              let rawGateID = object["gateID"] as? String,
              let rawProviderName = object["providerName"] as? String,
              let rawState = object["state"] as? String,
              let state = GateState(rawValue: rawState)
        else { throw SunrisePlanGateError.malformedSnapshot }

        let gateID = rawGateID.trimmingCharacters(in: .whitespacesAndNewlines)
        let providerName = rawProviderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !gateID.isEmpty, gateID.count <= 128,
              !providerName.isEmpty, providerName.count <= 80
        else { throw SunrisePlanGateError.malformedSnapshot }

        let summary = try decodeSummary(from: object)
        let items = try decodeItems(from: object)
        let actionTitle = try decodeActionTitle(from: object)
        let actionURL = try decodeActionURL(from: object)

        return Self(
            gateID: gateID,
            providerName: providerName,
            state: state,
            summary: summary,
            items: items,
            actionTitle: actionTitle,
            actionURL: actionURL,
            observedAt: observedAt
        )
    }

    private static func decodeSummary(from object: [String: Any]) throws -> String {
        guard let raw = object["summary"] else { return "" }
        guard let text = raw as? String, text.count <= 500 else {
            throw SunrisePlanGateError.malformedSnapshot
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeItems(from object: [String: Any]) throws -> [SunrisePlanItem] {
        guard let raw = object["items"] else { return [] }
        guard let list = raw as? [Any], list.count <= maximumItems else {
            throw SunrisePlanGateError.malformedSnapshot
        }
        return try list.map { entry in
            guard let item = entry as? [String: Any],
                  Set(item.keys).isSubset(of: ["title"]),
                  let rawTitle = item["title"] as? String
            else { throw SunrisePlanGateError.malformedSnapshot }
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count <= 200 else {
                throw SunrisePlanGateError.malformedSnapshot
            }
            return SunrisePlanItem(title: title)
        }
    }

    private static func decodeActionTitle(from object: [String: Any]) throws -> String? {
        guard let raw = object["actionTitle"], !(raw is NSNull) else { return nil }
        guard let text = raw as? String else { throw SunrisePlanGateError.malformedSnapshot }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 60 else {
            throw SunrisePlanGateError.malformedSnapshot
        }
        return trimmed
    }

    private static func decodeActionURL(from object: [String: Any]) throws -> URL? {
        guard let raw = object["actionURL"], !(raw is NSNull) else { return nil }
        guard let text = raw as? String,
              let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil
        else { throw SunrisePlanGateError.malformedSnapshot }
        return url
    }
}

/// UI-facing state of the optional external daily-plan gate during Sunrise.
public enum SunrisePlanGateStatus: Equatable, Sendable {
    case idle
    case checking
    case resolved(SunrisePlanGateSnapshot)
    case unconfigured
    case unavailable(String)
}

/// Best-effort completion notice sent back to a gate provider after Sunrise finishes.
public struct SunrisePlanGateCompletion: Encodable, Equatable, Sendable {
    public let schemaVersion: String
    public let gateID: String
    public let completedAt: Date
    public let note: String?

    public init(gateID: String, completedAt: Date, note: String? = nil) {
        self.schemaVersion = "sunrise-gate-ack/1"
        self.gateID = gateID
        self.completedAt = completedAt
        self.note = note
    }
}

/// The `plugin.json` describing one external daily-plan gate plugin.
public struct SunrisePlanGateManifest: Equatable, Sendable {
    public static let schemaVersion = "sunrise-gate-plugin/1"

    public let id: String
    public let name: String
    public let command: String
    public let arguments: [String]
    public let supportsAcknowledge: Bool

    public init(
        id: String,
        name: String,
        command: String,
        arguments: [String] = [],
        supportsAcknowledge: Bool = false
    ) {
        self.id = id
        self.name = name
        self.command = command
        self.arguments = arguments
        self.supportsAcknowledge = supportsAcknowledge
    }

    private static let allowedKeys: Set<String> = [
        "schemaVersion", "id", "name", "command", "arguments", "supportsAcknowledge"
    ]

    public static func decode(_ data: Data) throws -> Self {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: allowedKeys),
              object["schemaVersion"] as? String == schemaVersion,
              let id = object["id"] as? String, WorkBlockProviderEvent.isValidProviderID(id),
              let name = object["name"] as? String, (1 ... 80).contains(name.count),
              let command = object["command"] as? String, (1 ... 1024).contains(command.count)
        else { throw SunrisePlanGateError.malformedManifest }
        let arguments = (object["arguments"] as? [String]) ?? []
        let supportsAcknowledge = (object["supportsAcknowledge"] as? Bool) ?? false
        guard object["arguments"] == nil || object["arguments"] is [String],
              object["supportsAcknowledge"] == nil || object["supportsAcknowledge"] is Bool,
              arguments.count <= 32
        else { throw SunrisePlanGateError.malformedManifest }
        return Self(
            id: id,
            name: name,
            command: command,
            arguments: arguments,
            supportsAcknowledge: supportsAcknowledge
        )
    }

    /// Discovers every `sunrise-gate-plugin/1` manifest under `directory`,
    /// ignoring folders with other plugin schemas (such as `work-block-plugin/1`).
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

/// Provider-agnostic contract for checking and acknowledging an external daily-plan gate.
public protocol SunrisePlanGateProviding: Sendable {
    var providerID: String { get }
    var displayName: String { get }
    func checkGate(at date: Date) async -> SunrisePlanGateStatus
    func acknowledgeCompletion(_ completion: SunrisePlanGateCompletion, at date: Date) async
}
