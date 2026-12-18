import ArgumentParser
import CurfewKit
import Foundation

struct LimitsCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "limits",
        abstract: "Inspect or change weekly extension and override limits.",
        subcommands: [LimitsShowCommand.self, LimitsSetCommand.self, LimitsCancelCommand.self],
        defaultSubcommand: LimitsShowCommand.self
    )
}

struct LimitsShowCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show weekly limits, what remains this week, and any waiting raise."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        try Self.show(options: options)
    }

    static func show(options: CLIOptions, now: Date = Date()) throws {
        let settings = try loadSettings()
        if options.json {
            try CLIOutput.printJSON(jsonObject(
                settings: settings, store: .production(), now: now, calendar: .current
            ))
            return
        }
        let trackers = try BudgetCommand.trackers(
            settings: settings, store: .production(), now: now, calendar: .current
        )
        let lines = [
            "Extensions: \(trackers.extensions.remaining)/\(settings.extensionWeeklyLimit) remaining "
                + "(\(settings.extensionDurationMinutes) min each)",
            "Overrides: \(trackers.overrides.remaining)/\(settings.overrideWeeklyLimit) remaining "
                + "(\(settings.overrideDurationMinutes) min each)",
            "Resets: \(settings.resetWeekday.shortName)"
        ] + settings.pendingLimitChanges.map { "Waiting: " + $0.limit.waitingText($0, now: now) }
        try CLIText.print(lines.joined(separator: "\n"), title: "Weekly limits", options: options)
    }

    /// The `budget` fields, which older scripts read, plus the waiting raises.
    static func jsonObject(
        settings: CurfewSettings, store: EnforcementRuntimeStateStore, now: Date,
        calendar: Calendar
    ) throws -> [String: Any] {
        var object = try BudgetCommand.snapshot(
            settings: settings, store: store, now: now, calendar: calendar
        )
        object["pending_changes"] = try pendingJSON(settings)
        return object
    }

    static func pendingJSON(_ settings: CurfewSettings) throws -> [[String: Any]] {
        let iso = ISO8601DateFormatter()
        return try settings.pendingLimitChanges.map { change in
            var entry = try change.limit.valueJSON(change.value)
            entry["limit"] = change.limit.jsonName
            entry["requested_at"] = iso.string(from: change.requestedAt)
            entry["effective_at"] = iso.string(from: change.effectiveAt)
            return entry
        }
    }
}

extension WeeklyLimit {
    /// The name `limits cancel` accepts, matching the `limits set` option.
    var commandName: String {
        switch self {
        case .extensionCount: "extensions"
        case .extensionMinutes: "extension-minutes"
        case .overrideCount: "overrides"
        case .overrideMinutes: "override-minutes"
        }
    }

    /// Schema 1 reports durations in seconds, so the minute limits are named
    /// for durations rather than for their stored unit.
    var jsonName: String {
        switch self {
        case .extensionCount: "extension_count"
        case .extensionMinutes: "extension_duration"
        case .overrideCount: "override_count"
        case .overrideMinutes: "override_duration"
        }
    }

    var title: String {
        switch self {
        case .extensionCount: "Extensions per week"
        case .extensionMinutes: "Extension length"
        case .overrideCount: "Overrides per week"
        case .overrideMinutes: "Override length"
        }
    }

    var usesMinutes: Bool {
        self == .extensionMinutes || self == .overrideMinutes
    }

    func text(_ value: Int) -> String {
        usesMinutes ? "\(value) min" : "\(value)"
    }

    func valueJSON(_ value: Int) throws -> [String: Any] {
        try usesMinutes
            ? ["duration_seconds": CLIOutput.durationSeconds(value)]
            : ["weekly_limit": value]
    }

    func waitingText(_ change: PendingLimitChange, now: Date) -> String {
        let when = change.effectiveAt > now
            ? "on " + change.effectiveAt.formatted(date: .abbreviated, time: .shortened)
            : "once this Mac unlocks"
        return "\(title) rises to \(text(change.value)) \(when)."
    }

    static var commandNames: String {
        let names = allCases.map(\.commandName)
        return names.dropLast().joined(separator: ", ") + ", or " + (names.last ?? "")
    }
}
