import ArgumentParser
import CurfewKit
import Foundation

struct StatusOneThing: Equatable {
    let text: String
    let done: Bool
}

struct StatusContext: Equatable {
    var protectedWorkClaimsCount = 0
    var breakGlassActive = false
    var oneThing: StatusOneThing?
}

/// Prints the current enforcement phase and time remaining.
///
/// Reads the app's last settled observation without launching it. A missing
/// or stale observation is unknown, never a predicted schedule phase.
struct StatusCommand: ParsableCommand {
    /// ArgumentParser command metadata.
    static var configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show current enforcement phase and time remaining."
    )

    /// When true, emit a single JSON object suitable for piping to `jq`
    /// or reading from other tools.
    @OptionGroup var options: CLIOptions
    var json: Bool {
        options.json
    }

    /// Entry point — prints the last fresh app observation and read-only disk context.
    func run() throws {
        let now = Date()
        let status = CurfewObservedStatusStore().loadFresh(at: now)
        let context = Self.loadContext(now: now)

        if json {
            try CLIOutput.printJSON(Self.jsonObject(from: status, context: context))
        } else {
            try CLIText.print(
                Self.formatPlain(status: status, context: context),
                title: "Curfew status",
                options: options
            )
        }
    }

    // MARK: - Output formatters

    static func formatPlain(
        status: CurfewObservedStatus?,
        context: StatusContext = StatusContext()
    ) -> String {
        var lines = ["Phase: \(status?.phase ?? "unknown")"]

        if status == nil || status?.phase == "unknown" {
            lines.append(status?.availabilityDescription ?? "No recent Curfew status is available.")
        }
        if let status, status.health.status != "healthy" {
            let codeSuffix = status.health.code.map { " (\($0))" } ?? ""
            lines.append("Health: \(status.health.status)\(codeSuffix)")
        }
        if let gate = status?.activeGate {
            lines.append("Gate: \(gate)")
        }
        appendTimingLines(to: &lines, status: status)
        appendContextLines(to: &lines, context: context)
        return lines.joined(separator: "\n")
    }

    private static func appendTimingLines(
        to lines: inout [String],
        status: CurfewObservedStatus?
    ) {
        if let minutes = status?.minutesRemaining {
            lines.append("Remaining: \(minutes) min")
        }
        if let lock = status?.lockDate {
            lines.append("Locks at: \(formatTime(lock))")
        }
        if let unlock = status?.unlockDate {
            lines.append("Unlocks at: \(formatTime(unlock))")
        }
        if let overrideEnd = status?.overrideEndsAt {
            lines.append("Override ends at: \(formatTime(overrideEnd))")
        }
        if let warning = status?.warningStage, warning != "none" {
            lines.append("Warning: \(warning)")
        }
    }

    private static func appendContextLines(
        to lines: inout [String],
        context: StatusContext
    ) {
        if context.protectedWorkClaimsCount > 0 {
            lines.append("Protected work: \(context.protectedWorkClaimsCount) active claim(s)")
        }
        if context.breakGlassActive {
            lines.append("Break-glass: active")
        }
        if let oneThing = context.oneThing {
            let state = oneThing.done ? "done" : "open"
            lines.append("One thing: [\(state)] \(oneThing.text)")
        }
    }

    static func jsonObject(
        from status: CurfewObservedStatus?,
        context: StatusContext = StatusContext()
    ) throws -> [String: Any] {
        let iso = ISO8601DateFormatter()
        var health: [String: Any] = ["status": status?.health.status ?? "unknown"]
        if let code = status?.health.code {
            health["code"] = code
        }
        var obj: [String: Any] = [
            "phase": status?.phase ?? "unknown",
            "warning_stage": status?.warningStage ?? "none",
            "can_request_extension": status?.canRequestExtension ?? false,
            "health": health,
            "protected_work_claims": context.protectedWorkClaimsCount,
            "break_glass_active": context.breakGlassActive
        ]
        if let reason = status?.unavailableReason {
            obj["unavailable_reason"] = reason
        }
        if let mode = status?.mode {
            obj["mode"] = mode
        }
        if let remainingSeconds = status?.remainingSeconds {
            obj["remaining_seconds"] = remainingSeconds
        }
        if let lock = status?.lockDate {
            obj["lock_date"] = iso.string(from: lock)
        }
        if let unlock = status?.unlockDate {
            obj["unlock_date"] = iso.string(from: unlock)
        }
        if let overrideEnd = status?.overrideEndsAt {
            obj["override_ends_at"] = iso.string(from: overrideEnd)
        }
        if let gate = status?.activeGate {
            obj["active_gate"] = gate
        }
        if let oneThing = context.oneThing {
            obj["one_thing"] = [
                "text": oneThing.text,
                "done": oneThing.done
            ]
        }
        return obj
    }

    static func loadContext(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> StatusContext {
        let claims = ProtectedWorkStore().activeClaims(now: now).count
        let breakGlass = BreakGlassStore().activeRelease(now: now) != nil
        let oneThing = loadTodaysOneThing(now: now, calendar: calendar)
        return StatusContext(
            protectedWorkClaimsCount: claims,
            breakGlassActive: breakGlass,
            oneThing: oneThing
        )
    }

    private static func loadTodaysOneThing(
        now: Date,
        calendar: Calendar
    ) -> StatusOneThing? {
        guard let reflectionStore = try? openReflectionStore() else { return nil }
        let start = calendar.startOfDay(for: now)
        let padded = start.addingTimeInterval(-86400) ... now.addingTimeInterval(86400)
        let reflections = (try? reflectionStore.reflections(in: padded)) ?? []
        let events = (try? openActivityStore()?.events(in: padded)) ?? []
        guard let record = JournalDayBuilder.records(
            events: events,
            reflections: reflections,
            calendar: calendar
        ).first(where: { $0.day == start }),
              let text = record.oneThing
        else {
            return nil
        }
        return StatusOneThing(text: text, done: record.oneThingDone == true)
    }

    // MARK: - Formatting helpers

    private static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}
