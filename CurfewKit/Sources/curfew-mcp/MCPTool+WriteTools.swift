import CurfewKit
import Foundation

// MARK: - Consent-queue write tools

let requestExtensionTool = MCPTool(
    name: "curfew_request_extension",
    description: """
    Queues a request for a work-session extension (default +15 min). The \
    Curfew app will show the user a consent prompt; extensions are only \
    granted during warning stages (T-30 and T-15). Returns a request ID \
    you can poll with `curfew_request_status`.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "reason": [
                "type": "string",
                "description": "Why more time is needed (shown to the user)."
            ]
        ] as [String: Any],
        "required": ["reason"]
    ] as [String: Any],
    call: { arguments in
        let reason = arguments["reason"] as? String ?? ""
        let argsJSON = encodeArguments(["reason": reason])
        var request = MCPPendingRequest(tool: .requestExtension, argumentsJSON: argsJSON)
        request.signature = MCPRequestSigner.sign(request)
        do {
            _ = try MCPSocketClient.send(request)
        } catch {
            throw MCPToolError.queueUnavailable(
                "Could not write to request queue: \(error.localizedDescription)"
            )
        }
        return [textContent(
            "Extension request queued (ID: \(request.id.uuidString)).\n" +
                "Open the Curfew app to approve, or poll with curfew_request_status."
        )]
    }
)

/// Queues a schedule update for future days. Today's schedule is not
/// weakened by this path — the app's anti-bypass `SchedulePolicyEngine`
/// classifies the change and either applies immediately (`.stricter`),
/// defers to tomorrow (`.weaker`), or no-ops (`.noChange`). That
/// classification happens in the app, not here.
///
/// Arguments:
///   `weekday`       — one of "monday" … "sunday"
///   `lock_time`     — "HH:MM" (24 h)
///   `unlock_time`   — "HH:MM" (24 h), optional — defaults to current
///   `is_day_off`    — boolean, optional
let setScheduleTool = MCPTool(
    name: "curfew_set_schedule",
    description: """
    Queues a schedule change for a single weekday. Weakening changes \
    (later lock time, adding a day off) wait out a 24-hour cooldown; \
    strengthening changes apply at the next day boundary. Requires the \
    user to approve the change in the Curfew app unless the AI consent \
    policy is set to auto-approve.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "weekday": [
                "type": "string",
                "enum": [
                    "monday",
                    "tuesday",
                    "wednesday",
                    "thursday",
                    "friday",
                    "saturday",
                    "sunday"
                ]
            ],
            "lock_time": [
                "type": "string",
                "description": "24-hour time, HH:MM, e.g. \"18:00\"."
            ],
            "unlock_time": [
                "type": "string",
                "description": "Optional. Defaults to the day's current unlock time."
            ],
            "is_day_off": [
                "type": "boolean",
                "description": "Optional. Set true to mark the day off."
            ]
        ] as [String: Any],
        "required": ["weekday", "lock_time"]
    ] as [String: Any],
    call: { arguments in
        guard let weekdayString = arguments["weekday"] as? String,
              let lockTime = arguments["lock_time"] as? String
        else {
            throw MCPToolError.invalidArgument("weekday and lock_time are required.")
        }
        guard weekdayFromName(weekdayString) != nil else {
            throw MCPToolError.invalidArgument(
                "weekday must be one of monday…sunday."
            )
        }
        guard parseHHMM(lockTime) != nil else {
            throw MCPToolError.invalidArgument(
                "lock_time must be HH:MM (24-hour), e.g. \"18:00\"."
            )
        }
        if let unlock = arguments["unlock_time"] as? String, parseHHMM(unlock) == nil {
            throw MCPToolError.invalidArgument(
                "unlock_time must be HH:MM (24-hour)."
            )
        }

        // Shape stored verbatim so the app-side dispatcher can reconstruct
        // the exact user-facing consent prompt.
        var argsDict: [String: String] = [
            "weekday": weekdayString,
            "lock_time": lockTime
        ]
        if let unlock = arguments["unlock_time"] as? String {
            argsDict["unlock_time"] = unlock
        }
        if let off = arguments["is_day_off"] as? Bool {
            argsDict["is_day_off"] = String(off)
        }

        let argsJSON = encodeArguments(argsDict)
        var request = MCPPendingRequest(tool: .setSchedule, argumentsJSON: argsJSON)
        request.signature = MCPRequestSigner.sign(request)
        do {
            _ = try MCPSocketClient.send(request)
        } catch {
            throw MCPToolError.queueUnavailable(
                "Could not write to request queue: \(error.localizedDescription)"
            )
        }
        return [textContent(
            "Schedule change queued (ID: \(request.id.uuidString)).\n" +
                "Open the Curfew app to review, or poll with curfew_request_status."
        )]
    }
)

let requestStatusTool = MCPTool(
    name: "curfew_request_status",
    description: """
    Returns the current approval status for a pending MCP write request. \
    Pass the `request_id` returned by `curfew_request_extension` or \
    `curfew_request_override`. Status is one of: pending, approved, denied.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "request_id": [
                "type": "string",
                "description": "UUID returned by the write tool."
            ]
        ] as [String: Any],
        "required": ["request_id"]
    ] as [String: Any],
    call: { arguments in
        guard let idString = arguments["request_id"] as? String,
              let id = UUID(uuidString: idString) else {
            throw MCPToolError.invalidArgument("Invalid request_id UUID.")
        }
        let requests = MCPRequestQueue.load()
        guard let request = requests.first(where: { $0.id == id }) else {
            return [textContent("Request \(idString) not found (may have been pruned).")]
        }
        var lines = ["Status: \(request.status.rawValue)"]
        if let resolved = request.resolvedAt {
            lines.append("Resolved at: \(ISO8601DateFormatter().string(from: resolved))")
        }
        if let denial = request.denialReason {
            lines.append("Denial reason: \(denial)")
        }
        return [textContent(lines.joined(separator: "\n"))]
    }
)

// MARK: - Argument helpers

private func weekdayFromName(_ name: String) -> Weekday? {
    switch name.lowercased() {
    case "monday": .monday
    case "tuesday": .tuesday
    case "wednesday": .wednesday
    case "thursday": .thursday
    case "friday": .friday
    case "saturday": .saturday
    case "sunday": .sunday
    default: nil
    }
}

/// Parses a strict "HH:MM" 24-hour string. Rejects "24:00", "09:5",
/// negative values, and anything with extra whitespace. Returns minutes
/// past midnight on success.
private func parseHHMM(_ text: String) -> Int? {
    let parts = text.split(separator: ":")
    guard parts.count == 2,
          let hour = Int(parts[0]),
          let minute = Int(parts[1]),
          hour >= 0, hour < 24, minute >= 0, minute < 60
    else { return nil }
    return hour * 60 + minute
}

/// JSON-encodes `arguments` to a compact string for storage in the queue.
private func encodeArguments(_ args: [String: String]) -> String {
    let data = try? JSONSerialization.data(withJSONObject: args, options: [.sortedKeys])
    return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
}
