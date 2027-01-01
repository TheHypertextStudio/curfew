import CurfewKit
import Foundation

// MARK: - History tools

let activityTool = MCPTool(
    name: "curfew_activity",
    description: """
    Returns recent activity events from the local log, and early unlocks \
    with their reasons from the person's other devices. Pass \
    `{"period": "today"}` to limit to today's events or \
    `{"period": "week"}` (default) for the full current week.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "period": [
                "type": "string",
                "enum": ["today", "week"],
                "description": "Time window: \"today\" or \"week\" (default)."
            ]
        ] as [String: Any],
        "required": [] as [String]
    ] as [String: Any],
    call: { arguments in
        let period = arguments["period"] as? String ?? "week"
        // The JSON schema advertises only "today" and "week"; enforce that
        // here so malformed callers get a clear JSON-RPC error instead of
        // silently being coerced to the default "week" branch.
        guard period == "today" || period == "week" else {
            throw MCPToolError.invalidArgument(
                "period must be \"today\" or \"week\" (got \"\(period)\")."
            )
        }
        let now = Date()
        let calendar = Calendar.current
        let rangeStart: Date = period == "today"
            ? calendar.startOfDay(for: now)
            : calendar.startOfWeek(for: now)

        let store = openSharedActivityStore()
        let events = (try? store?.events(in: rangeStart ... now)) ?? []
        let unlocks = (try? SyncedUnlockLog.unlocks(in: rangeStart ... now)) ?? []
        guard store != nil || !unlocks.isEmpty else {
            return [textContent("No activity log found. Has Curfew been launched yet?")]
        }
        guard !events.isEmpty || !unlocks.isEmpty else {
            return [textContent("No events for \(period).")]
        }
        let lines = activityLines(events: events, unlocks: unlocks)
        return [textContent("Activity (\(period)):\n" + lines.joined(separator: "\n"))]
    }
)

/// One line per event and early unlock, newest first.
func activityLines(events: [ActivityEvent], unlocks: [SyncedUnlock]) -> [String] {
    let iso = ISO8601DateFormatter()
    let entries = events.map { (timestamp: $0.timestamp, detail: eventDetail($0)) }
        + unlocks.map { (timestamp: $0.startsAt, detail: "early_unlock \($0.summary)") }
    return entries.sorted { $0.timestamp > $1.timestamp }
        .map { "  \(iso.string(from: $0.timestamp))  \($0.detail)" }
}

/// Read-only access to the user's morning/evening reflections so an assistant
/// can use "how did the user say the day went?" as context. There is
/// deliberately no write counterpart — reflections are human-authored only.
let reflectionsTool = MCPTool(
    name: "curfew_get_reflections",
    description: """
    Returns the user's recorded start-of-work and lockout reflections. \
    Pass `{"period": "today"}` for today or \
    `{"period": "week"}` (default) for the current week, and an optional \
    `{"gate": "morning"|"evening"}` to filter. Each reflection lists its \
    answers as {prompt, type, value}. Read-only.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "period": [
                "type": "string",
                "enum": ["today", "week"],
                "description": "Time window: \"today\" or \"week\" (default)."
            ],
            "gate": [
                "type": "string",
                "enum": ["morning", "evening"],
                "description": "Optional gate filter."
            ]
        ] as [String: Any],
        "required": [] as [String]
    ] as [String: Any],
    call: { arguments in
        let period = arguments["period"] as? String ?? "week"
        guard period == "today" || period == "week" else {
            throw MCPToolError.invalidArgument(
                "period must be \"today\" or \"week\" (got \"\(period)\")."
            )
        }
        var gateFilter: ReflectionGate?
        if let gateString = arguments["gate"] as? String {
            guard let gate = ReflectionGate(rawValue: gateString) else {
                throw MCPToolError.invalidArgument(
                    "gate must be \"morning\" or \"evening\"."
                )
            }
            gateFilter = gate
        }

        let now = Date()
        let calendar = Calendar.current
        let rangeStart: Date = period == "today"
            ? calendar.startOfDay(for: now)
            : calendar.startOfWeek(for: now)

        guard let store = openSharedReflectionStore() else {
            return [textContent("No reflections found. Has Curfew been launched yet?")]
        }
        let reflections = ((try? store.reflections(in: rangeStart ... now)) ?? [])
            .filter { gateFilter == nil || $0.gate == gateFilter }

        let iso = ISO8601DateFormatter()
        let payload: [String: Any] = [
            "period": period,
            "reflections": reflections.map { reflection in
                [
                    "timestamp": iso.string(from: reflection.timestamp),
                    "gate": reflection.gate.rawValue,
                    "answers": reflection.answers.map(reflectionAnswerJSON)
                ] as [String: Any]
            }
        ]
        return [jsonContent(payload)]
    }
)

/// Device-attributed weekly summary. Feeds reflection-style conversations
/// ("How did this week go?") without each assistant having to re-derive
/// the rollup from raw activity events.
let weeklySummaryTool = MCPTool(
    name: "curfew_get_weekly_summary",
    description: """
    Returns this week's activity rollup: days with lockout, extensions and \
    overrides used, and a current streak count. The device attribution \
    field echoes the local device name today; multi-device aggregation \
    lands when CloudKit device records ship.
    """,
    inputSchema: emptySchema(),
    call: { _ in
        let settings = loadSharedSettings()
        let now = Date()
        let calendar = Calendar.current
        let weekStart = calendar.startOfWeek(for: now)
        let weekEnd = calendar.date(
            byAdding: .day,
            value: 7,
            to: weekStart
        ) ?? weekStart

        guard let store = openSharedActivityStore() else {
            return [textContent(
                "No activity log found. Has Curfew been launched yet?"
            )]
        }
        let events = (try? store.events(in: weekStart ... weekEnd)) ?? []
        let rollup = ActivityRollups.weeklyRollup(
            events: events,
            weekStart: weekStart,
            calendar: calendar
        )

        let deviceName = Host.current().localizedName
            ?? ProcessInfo.processInfo.hostName

        // Per-device override breakdown. `loadSharedOverrideEvents` reads
        // the same UserDefaults-backed log the app writes on each override
        // grant, so attribution is accurate even when `curfew-mcp` is
        // invoked from a shell that hasn't opened the app.
        let overrideEvents = loadSharedOverrideEvents()
        var overridesByDevice: [String: Int] = [:]
        for event in overrideEvents
            where event.timestamp >= weekStart && event.timestamp < weekEnd {
            overridesByDevice[event.deviceName, default: 0] += 1
        }

        let payload: [String: Any] = [
            "week_of": ISO8601DateFormatter().string(from: weekStart),
            "days_held": rollup.daysWithLockout,
            "extensions_used": rollup.totalExtensionCount,
            "extension_minutes": rollup.totalExtensionMinutes,
            "overrides_used": rollup.totalOverrideCount,
            "override_minutes": rollup.totalOverrideMinutes,
            "streak": rollup.streak,
            "device": deviceName,
            "overrides_by_device": overridesByDevice
        ]
        return [jsonContent(payload)]
    }
)

/// Reads the app's persisted override-event log from UserDefaults so
/// `curfew_get_weekly_summary` can surface per-device attribution
/// without opening an `NSObject`-bound settings store.
private func loadSharedOverrideEvents() -> [OverrideEvent] {
    let defaults = UserDefaults(suiteName: SharedPaths.defaultsSuiteName) ?? .standard
    return CurfewSettingsStore(defaults: defaults).loadOverrideEvents()
}

/// Opens the shared reflection SQLite database read-only. Returns nil when the
/// app hasn't recorded any reflections yet (file absent).
private func openSharedReflectionStore() -> ReflectionStore? {
    guard FileManager.default.fileExists(
        atPath: SharedPaths.reflectionDatabase.path
    ) else {
        return nil
    }
    return try? ReflectionStore(databaseURL: SharedPaths.reflectionDatabase)
}

/// Returns a short human-readable label for `event`, used in the activity
/// tool's output lines.
private func eventDetail(_ event: ActivityEvent) -> String {
    // Every label starts with the event kind's persisted raw value, so the
    // bare kinds print that value as-is.
    switch event.kind {
    case .sessionStarted, .sessionEnded, .lockoutStarted, .lockoutEnded, .dayOff:
        event.kind.rawValue
    case .warningEscalated:
        "warning \(event.note ?? "?") (\(event.minutesValue ?? 0) min remaining)"
    case .extensionGranted, .overrideGranted:
        "\(event.kind.rawValue) +\(event.minutesValue ?? 0) min"
    case .reflectionRecorded: "reflection_recorded (\(event.gateKind))"
    case .dayEnded: "day_ended \(event.note ?? "?") (\(event.minutesValue ?? 0) min from curfew)"
    case .oneThingAnswered: "one_thing_answered \(event.note ?? "?")"
    }
}
