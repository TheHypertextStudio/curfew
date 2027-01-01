import CurfewKit
import Foundation

/// A single tool exposed by `curfew-mcp`. Tools map directly to MCP
/// `tools/list` entries and `tools/call` handlers.
///
/// Each tool is responsible for reading shared storage and returning content
/// that the MCP client (Claude, Cursor, …) can interpret.
struct MCPTool: @unchecked Sendable {
    /// Stable identifier sent in `tools/list` and matched in `tools/call`.
    let name: String

    /// Human-readable description shown to the AI model in `tools/list`.
    let description: String

    /// JSON Schema object describing the tool's `arguments` payload.
    let inputSchema: [String: Any]

    /// Invoked with the parsed arguments from `tools/call params.arguments`.
    /// Returns an array of MCP content objects (each `{"type":"text","text":"…"}`).
    /// Throws on unrecoverable errors; the server maps throws to JSON-RPC errors.
    let call: (_ arguments: [String: Any]) throws -> [[String: Any]]

    /// All tools registered in the server. Append new tools here; order
    /// determines the listing sent to the client.
    ///
    /// `request_override` is intentionally absent: override grants depend
    /// on the in-app friction model (5-minute cooldown + 50-character
    /// reason + 3-second confirm hold) which doesn't translate to a
    /// remote channel. The audit's C6 finding details the bypass that
    /// the previous surface created.
    static let all: [MCPTool] = [
        statusTool,
        scheduleTool,
        budgetTool,
        activityTool,
        timeRemainingTool,
        weeklySummaryTool,
        reflectionsTool,
        requestExtensionTool,
        setScheduleTool,
        requestStatusTool,
        declareWorkTool,
        releaseWorkTool,
        startWorkBlockTool
    ]
}

// MARK: - Errors

/// Failure modes for MCP tool `call` closures. Thrown values are mapped to
/// JSON-RPC error responses by the server's dispatch loop.
enum MCPToolError: Error, LocalizedError {
    /// A required argument was missing, had the wrong type, or failed
    /// a domain-level constraint (e.g. override reason too short).
    case invalidArgument(String)

    /// The shared request-queue file could not be written — typically a
    /// sandboxing or permissions issue. The MCP client should retry after
    /// confirming the app is running.
    case queueUnavailable(String)

    /// The user's configuration forbids this call outright. Distinct from
    /// `invalidArgument` because retrying with different arguments will not
    /// help — only the user changing a setting will.
    case policyRefused(String)

    /// Localised message surfaced back to the MCP client as the
    /// JSON-RPC error's `message` field.
    var errorDescription: String? {
        switch self {
        case .invalidArgument(let msg): msg
        case .queueUnavailable(let msg): msg
        case .policyRefused(let msg): msg
        }
    }
}

// MARK: - Shared helpers

/// Opens the settings using the Curfew app's UserDefaults suite.
func loadSharedSettings() -> CurfewSettings {
    CurfewSettingsStore.production().load()
}

/// Opens the shared activity SQLite database. Returns nil when the app
/// hasn't been launched yet.
func openSharedActivityStore() -> ActivityStore? {
    guard FileManager.default.fileExists(
        atPath: SharedPaths.activityDatabase.path
    ) else {
        return nil
    }
    return try? ActivityStore(databaseURL: SharedPaths.activityDatabase)
}

/// Wraps a plain text string in an MCP content object.
func textContent(_ text: String) -> [String: Any] {
    ["type": "text", "text": text]
}

/// Empty JSON Schema for tools that take no arguments.
func emptySchema() -> [String: Any] {
    ["type": "object", "properties": [String: Any](), "required": [String]()]
}

/// Wraps a JSON-encodable dictionary as an MCP text-content block. The
/// MCP spec doesn't have a first-class "structured JSON" content type
/// today, so we serialize the dictionary and mark it with a `text/json`
/// leading comment so clients can branch on it.
func jsonContent(_ payload: [String: Any]) -> [String: Any] {
    guard
        let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys]
        ),
        let text = String(data: data, encoding: .utf8)
    else {
        return textContent("{}")
    }
    return ["type": "text", "text": text]
}
