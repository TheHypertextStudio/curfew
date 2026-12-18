import ArgumentParser
import CurfewKit
import Foundation

/// Starts or extends a work block from a script, a hook or a terminal.
///
/// A block is a commitment, so this command can only make one longer. `end`
/// exists only to say so: the owner ends a block early with break-glass, and
/// otherwise it runs to its planned end.
struct BlockCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "block",
        abstract: "Start or extend a work block. A block cannot be ended early from here.",
        subcommands: [BlockStartCommand.self, BlockEndCommand.self]
    )
}

struct BlockStartCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "start",
        abstract: "Start a work block for a saved profile, or extend the one running.",
        discussion: """
        --until takes a UTC or offset ISO 8601 time (2027-01-15T08:00:00Z), a \
        time of day (17:30, the next one to come), or a length (+90m, +2h). \
        Repeating the command for the same profile extends the block when the \
        new end is later and changes nothing when it is earlier. A block \
        started this way can run at most 12 hours.
        """
    )

    @Option(
        name: .shortAndLong,
        help: "The name of a work block profile in Settings → Work blocks."
    )
    var profile: String

    @Option(name: .shortAndLong, help: "When the block ends.")
    var until: String

    @OptionGroup var options: CLIOptions

    func run() throws {
        try CLIText.print(output(
            inbox: WorkBlockInbox(),
            profiles: WorkBlockStore().loadProfiles(),
            now: Date(),
            wait: 5
        ), title: "Work block", options: options)
    }

    func output(
        inbox: WorkBlockInbox,
        profiles: [WorkBlockProfile],
        now: Date,
        wait: TimeInterval
    ) throws -> String {
        let request = try WorkBlockStartRequest(
            profile: profile,
            until: BlockUntil.parse(until, now: now, calendar: .current),
            source: .cli
        )
        _ = try request.validate(profiles: profiles, at: now)
        try inbox.submit(request)
        switch inbox.waitForOutcome(of: request.id, timeout: wait) {
        case .success(let result):
            return try render(result.wireObject)
        case .failure(let error):
            throw error
        case nil:
            return try render([
                "status": "queued", "profile": request.profile,
                "until": ISO8601DateFormatter().string(from: request.until)
            ], text: "Queued. Curfew starts it as soon as the app is running.")
        }
    }

    private func render(_ object: [String: String], text: String? = nil) throws -> String {
        if options.json {
            // The CLI envelope owns "status", so the block's outcome travels as block_status.
            var fields = object
            fields["block_status"] = fields.removeValue(forKey: "status")
            let data = try CLIOutput.data(fields)
            return String(bytes: data, encoding: .utf8) ?? "{}"
        }
        if let text { return text }
        let until = ISO8601DateFormatter().date(from: object["until"] ?? "") ?? Date()
        let local = until.formatted(date: .omitted, time: .shortened)
        return switch object["status"] {
        case "extended": "Extended \(object["profile"] ?? "") to \(local)."
        case "unchanged": "\(object["profile"] ?? "") already runs until \(local). Nothing changed."
        default: "Started \(object["profile"] ?? "") until \(local)."
        }
    }
}

struct BlockEndCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "end",
        abstract: "Explain why a work block cannot be ended from here."
    )

    func run() throws {
        throw CLIError(
            "block.end_refused",
            "A work block runs until its planned end.",
            action: "Scripts can start or extend a block, never end it. To end it early, run:\n"
                + "    sudo curfew-ctl break-glass",
            exitStatus: 69
        )
    }
}

enum BlockUntil {
    static func parse(_ text: String, now: Date, calendar: Calendar) throws -> Date {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("+"), let unit = trimmed.last,
           let amount = Int(trimmed.dropFirst().dropLast()), amount > 0 {
            switch unit {
            case "m": return now.addingTimeInterval(TimeInterval(amount) * 60)
            case "h": return now.addingTimeInterval(TimeInterval(amount) * 3600)
            default: break
            }
        }
        if let date = ISO8601DateFormatter().date(from: trimmed) { return date }
        let parts = trimmed.split(separator: ":")
        if parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
           (0 ..< 24).contains(hour), (0 ..< 60).contains(minute),
           let next = calendar.nextDate(
               after: now,
               matching: DateComponents(hour: hour, minute: minute, second: 0),
               matchingPolicy: .nextTime
           ) {
            return next
        }
        throw ValidationError(
            "--until must be an ISO 8601 time, a time of day such as 17:30, or a length such as +90m."
        )
    }
}
