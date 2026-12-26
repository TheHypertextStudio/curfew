import ArgumentParser
import CurfewKit
import Foundation

/// Prints recent activity events from the local log, with the early unlocks
/// that other devices on the account shared.
struct ActivityCommand: ParsableCommand {
    /// ArgumentParser command metadata — name, short abstract, and
    /// usage. Read by the parent `curfew-ctl` to build its help output.
    static var configuration = CommandConfiguration(
        commandName: "activity",
        abstract: "Show recent activity, including early unlocks from your other devices."
    )

    /// Narrow the output to events from today only.
    @Flag(name: .long, help: "Show only today's events.")
    var today: Bool = false

    @Option(name: .long, help: "Number of days to include, counting today.")
    var days: Int?

    mutating func validate() throws {
        if let days, days < 1 {
            throw ValidationError("--days must be at least 1.")
        }
        if today, days != nil {
            throw ValidationError("Use either --today or --days.")
        }
    }

    /// Emit JSON rather than the default human-readable format.
    @OptionGroup var options: CLIOptions
    var json: Bool {
        options.json
    }

    /// Entry point — opens the activity store, filters to the requested
    /// window, and prints each event.
    func run() throws {
        let now = Date()
        let calendar = Calendar.current
        let rangeStart: Date = if today {
            calendar.startOfDay(for: now)
        } else if let days {
            calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now))
                ?? calendar.startOfDay(for: now)
        } else {
            // Week view: events since Monday of the current week.
            calendar.startOfWeek(for: now)
        }

        let store = try openActivityStore()
        let events = try store?.events(in: rangeStart ... now) ?? []
        let unlocks = try SyncedUnlockLog.unlocks(in: rangeStart ... now)
        if json {
            let data = try Self.jsonData(events: events, unlocks: unlocks)
            print(String(data: data, encoding: .utf8) ?? "{}")
        } else if events.isEmpty, unlocks.isEmpty {
            try CLIText.print(
                store == nil
                    ? "No activity log is available. Open Curfew to start recording activity."
                    : "No events in the requested range.",
                title: "Activity",
                options: options
            )
        } else {
            try printPlain(events: events, unlocks: unlocks)
        }
    }

    // MARK: - Output formatters

    private func printPlain(events: [ActivityEvent], unlocks: [SyncedUnlock]) throws {
        try CLIText.print(
            Self.formatPlain(events: events, unlocks: unlocks, includeDates: !today),
            title: "Activity",
            options: options,
            page: true
        )
    }

    static func formatPlain(
        events: [ActivityEvent],
        unlocks: [SyncedUnlock] = [],
        includeDates: Bool,
        calendar: Calendar = .current
    ) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short

        let ordered = (
            events.map { (timestamp: $0.timestamp, label: eventLabel($0)) }
                + unlocks.map { (timestamp: $0.startsAt, label: $0.summary) }
        ).sorted { $0.timestamp > $1.timestamp }
        guard includeDates else {
            return ordered.map { entry in
                "\(timeFormatter.string(from: entry.timestamp))  \(entry.label)"
            }.joined(separator: "\n")
        }

        let currentYear = calendar.component(.year, from: Date())
        let sameYearFormatter = DateFormatter()
        sameYearFormatter.calendar = calendar
        sameYearFormatter.timeZone = calendar.timeZone
        sameYearFormatter.dateFormat = "MMM d"

        let fullYearFormatter = DateFormatter()
        fullYearFormatter.calendar = calendar
        fullYearFormatter.timeZone = calendar.timeZone
        fullYearFormatter.dateFormat = "MMM d, yyyy"

        var sections: [String] = []
        var activeDay: Date?
        var activeLines: [String] = []

        func flushSection() {
            guard let activeDay, !activeLines.isEmpty else { return }
            let formatter = calendar.component(.year, from: activeDay) == currentYear
                ? sameYearFormatter
                : fullYearFormatter
            let header = formatter.string(from: activeDay)
            sections.append(([header] + activeLines).joined(separator: "\n"))
        }

        for entry in ordered {
            let day = calendar.startOfDay(for: entry.timestamp)
            if day != activeDay {
                flushSection()
                activeDay = day
                activeLines = []
            }
            let time = timeFormatter.string(from: entry.timestamp)
            activeLines.append("  \(time)  \(entry.label)")
        }
        flushSection()
        return sections.joined(separator: "\n\n")
    }

    static func jsonData(
        events: [ActivityEvent], unlocks: [SyncedUnlock] = []
    ) throws -> Data {
        let iso = ISO8601DateFormatter()
        let items: [[String: Any]] = try events.map { event in
            var obj: [String: Any] = [
                "timestamp": iso.string(from: event.timestamp),
                "kind": event.kind.rawValue,
                "gate_kind": event.gateKind
            ]
            if let minutes = event.minutesValue {
                obj["seconds"] = try CLIOutput.durationSeconds(minutes)
            }
            if let note = event.note {
                obj["note"] = note
            }
            return obj
        }
        let early: [[String: Any]] = try unlocks.map { unlock in
            var obj: [String: Any] = [
                "timestamp": iso.string(from: unlock.startsAt),
                "kind": unlock.kind,
                "reason": unlock.reason,
                "origin": unlock.origin.rawValue
            ]
            if let minutes = unlock.durationMinutes {
                obj["seconds"] = try CLIOutput.durationSeconds(minutes)
            }
            if let label = unlock.label {
                obj["label"] = label
            }
            return obj
        }
        return try CLIOutput.data(["events": items, "early_unlocks": early])
    }

    // MARK: - Helpers

    private static func eventLabel(_ event: ActivityEvent) -> String {
        switch event.kind {
        case .sessionStarted:
            return "Session started"
        case .sessionEnded:
            return "Session ended"
        case .warningEscalated:
            let stage = event.note ?? "T-?"
            let mins = event.minutesValue.map { "\($0) min" } ?? ""
            return "Warning: \(stage) (\(mins) remaining)"
        case .lockoutStarted:
            return "Lockout started"
        case .lockoutEnded:
            return "Lockout ended"
        case .extensionGranted, .overrideGranted:
            return grantLabel(event)
        case .dayOff:
            return "Day off"
        case .reflectionRecorded:
            return "Reflection recorded (\(event.gateKind))"
        case .dayEnded:
            let how = event.note == DayEndCause.calledItADay.rawValue
                ? "called it a day" : "the lock ended it"
            return "Day ended: \(how) (\(event.minutesValue ?? 0) min from curfew)"
        case .oneThingAnswered:
            let done = event.note == OneThingOutcome.doneNote
            return done ? "Did the one thing" : "Did not do the one thing"
        }
    }

    private static func grantLabel(_ event: ActivityEvent) -> String {
        let mins = event.minutesValue.map { "+\($0) min" } ?? ""
        guard event.kind == .overrideGranted else {
            return "Extension granted \(mins)"
        }
        let reason = event.note.map { " — \($0)" } ?? ""
        return "Override granted \(mins)\(reason)"
    }
}
