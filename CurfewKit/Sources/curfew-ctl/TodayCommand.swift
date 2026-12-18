import ArgumentParser
import CurfewKit
import Foundation

/// Today's actions from a terminal: the one thing, more time, and Call it a
/// day. The running app performs each one through the same method its Today
/// buttons call, so budgets, gates, and the Journal behave identically.
/// A person at a terminal acts directly: these commands ignore the assistant
/// setting and never pass through the assistant approval queue.
struct TodayCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "today",
        abstract: "Name or tick today's one thing, take more time, or lock now.",
        subcommands: [
            TodayOneThingCommand.self,
            TodayMoreTimeCommand.self,
            TodayLockCommand.self
        ]
    )
}

struct TodayOneThingCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "one-thing",
        abstract: "Show, name, or tick today's one thing."
    )

    @Argument(help: "What today is for. Omit to show today's one thing.")
    var text: String?
    @Flag(help: "Mark today's one thing done.")
    var done = false
    @Flag(help: "Mark today's one thing not done.")
    var notDone = false
    @Flag(name: [.long, .customShort("n")], help: "Show the change without making it.")
    var dryRun = false
    @OptionGroup var options: CLIOptions

    mutating func validate() throws {
        if done, notDone {
            throw ValidationError("Use either --done or --not-done.")
        }
        if text != nil, done || notDone {
            throw ValidationError("Name the one thing or mark it, not both.")
        }
        if let text, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ValidationError("The one thing cannot be blank.")
        }
    }

    func run() throws {
        let result = try execute(in: .production(options: options))
        try printTodayResult(result, text: Self.text(for: result), options: options)
    }

    var action: TodayAction? {
        if let text {
            return .setOneThing(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return done || notDone ? .markOneThing(done: done) : nil
    }

    func execute(in environment: TodayEnvironment) throws -> [String: Any] {
        guard let action else {
            return ["one_thing": oneThingObject(environment.oneThing())]
        }
        _ = try environment.runningStatus()
        if case .markOneThing = action, environment.oneThing() == nil {
            throw CLIError(
                "state.operation_failed",
                "Today has no one thing to mark yet.",
                action: "Name one with curfew-ctl today one-thing \"<what today is for>\".",
                exitStatus: 1
            )
        }
        var result: [String: Any] = ["dry_run": dryRun, "action": Self.name(action)]
        if case .setOneThing(let text) = action {
            result["text"] = text
        }
        if case .markOneThing(let done) = action {
            result["done"] = done
        }
        if dryRun {
            return result
        }
        try environment.perform(action, refusal: "Curfew did not change today's one thing.")
        result["outcome"] = TodayActionOutcome.applied.rawValue
        result["one_thing"] = oneThingObject(environment.oneThing())
        return result
    }

    private func oneThingObject(_ oneThing: StatusOneThing?) -> Any {
        oneThing.map { ["text": $0.text, "done": $0.done] as [String: Any] } ?? NSNull()
    }

    private static func name(_ action: TodayAction) -> String {
        if case .setOneThing = action {
            return "set_one_thing"
        }
        return "mark_one_thing"
    }

    private static func text(for result: [String: Any]) -> String {
        let preview = result["dry_run"] as? Bool == true
        if let text = result["text"] as? String {
            return preview ? "Would name today's one thing: \(text)" : "Today's one thing: \(text)"
        }
        if let done = result["done"] as? Bool {
            let state = done ? "done" : "not done"
            return preview ? "Would mark today's one thing \(state)." :
                "Marked today's one thing \(state)."
        }
        guard let current = result["one_thing"] as? [String: Any],
              let text = current["text"] as? String else {
            return "Today has no one thing yet."
        }
        return "One thing: \(text) (\(current["done"] as? Bool == true ? "done" : "open"))"
    }
}

struct TodayMoreTimeCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "more-time",
        abstract: "Take one of this week's extensions, as Today's More time does."
    )

    @Flag(name: [.long, .customShort("n")], help: "Show the change without making it.")
    var dryRun = false
    @OptionGroup var options: CLIOptions

    func run() throws {
        let result = try execute(in: .production(options: options))
        let minutes = (result["extension_seconds"] as? Int ?? 0) / 60
        let text = dryRun ? "Would add \(minutes) more minutes before curfew." :
            "Added \(minutes) more minutes before curfew."
        try printTodayResult(result, text: text, options: options)
    }

    func execute(in environment: TodayEnvironment) throws -> [String: Any] {
        let status = try environment.runningStatus()
        guard status.canRequestExtension else {
            throw CLIError(
                "state.operation_failed",
                "More time is not offered right now.",
                action: "Curfew offers more time as curfew approaches, while this week's " +
                    "extensions last.",
                exitStatus: 1
            )
        }
        var result: [String: Any] = try [
            "action": "more_time",
            "dry_run": dryRun,
            "extension_seconds": CLIOutput.durationSeconds(
                environment.settings().extensionDurationMinutes
            )
        ]
        if dryRun {
            return result
        }
        try environment.perform(.moreTime, refusal: "Curfew did not add more time.")
        result["outcome"] = TodayActionOutcome.applied.rawValue
        return result
    }
}

/// Call it a day from a terminal. Locking is the one Today action that is
/// hard to take back, since ending a lock early needs an override on the
/// lock screen, so it asks first unless --yes says the person already did.
struct TodayLockCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "lock",
        abstract: "Call it a day: lock this Mac now until the scheduled unlock.",
        discussion: "Asks for confirmation. Ending the lock early takes an override in Curfew."
    )

    @Flag(name: [.long, .customShort("y")], help: "Lock without asking for confirmation.")
    var yes = false
    @Flag(name: [.long, .customShort("n")], help: "Show the change without making it.")
    var dryRun = false
    @OptionGroup var options: CLIOptions

    func run() throws {
        let result = try execute(in: .production(options: options))
        let unlock = (result["unlock_date"] as? String).flatMap(ISO8601DateFormatter().date)
        let until = unlock.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        let text = switch result["outcome"] as? String {
        case "applied": "Locked\(until)."
        case "declined": "Curfew did not lock."
        default: "Would lock this Mac now\(until)."
        }
        try printTodayResult(result, text: text, options: options)
    }

    func execute(in environment: TodayEnvironment) throws -> [String: Any] {
        let status = try environment.runningStatus()
        guard ["working", "warning"].contains(status.phase), let unlock = status.unlockDate else {
            throw CLIError(
                "state.operation_failed",
                "Curfew can end the day only while the working day is running.",
                exitStatus: 1
            )
        }
        var result: [String: Any] = [
            "action": "lock",
            "dry_run": dryRun,
            "unlock_date": ISO8601DateFormatter().string(from: unlock)
        ]
        if dryRun {
            return result
        }
        let time = unlock.formatted(date: .omitted, time: .shortened)
        if !yes, try !environment.confirm(
            "Lock this Mac now until \(time)? Ending the lock early takes an override. [y/N]"
        ) {
            result["outcome"] = "declined"
            return result
        }
        try environment.perform(.lock, refusal: "Curfew did not lock.")
        result["outcome"] = TodayActionOutcome.applied.rawValue
        return result
    }
}

private func printTodayResult(_ result: [String: Any], text: String, options: CLIOptions) throws {
    if options.json {
        try CLIOutput.printJSON(result)
    } else {
        try CLIText.print(text, title: "Today", options: options)
    }
}
