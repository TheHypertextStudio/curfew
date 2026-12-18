import ArgumentParser
import CurfewKit
import Foundation

struct LimitsSetCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Change how many extensions and overrides you get each week, and how long each lasts.",
        discussion: """
        Lowering a limit takes effect now. Raising one waits 24 hours, as it does in Curfew Settings.
        """
    )

    @Option(help: "Extensions per week, from 0 to 10.") var extensions: Int?
    @Option(help: "Minutes per extension, from 5 to 60 in steps of 5.") var extensionMinutes: Int?
    @Option(help: "Overrides per week, from 0 to 10.") var overrides: Int?
    @Option(help: "Minutes per override, from 15 to 60 in steps of 5.") var overrideMinutes: Int?
    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(name: [.long, .customShort("y")], help: "Save without asking for confirmation.")
    var yes = false
    @OptionGroup var options: CLIOptions

    var requested: [WeeklyLimit: Int] {
        let values: [WeeklyLimit: Int?] = [
            .extensionCount: extensions, .extensionMinutes: extensionMinutes,
            .overrideCount: overrides, .overrideMinutes: overrideMinutes
        ]
        return values.compactMapValues(\.self)
    }

    mutating func validate() throws {
        guard !requested.isEmpty else {
            throw ValidationError(
                "Pass --extensions, --extension-minutes, --overrides, or --override-minutes."
            )
        }
        for limit in WeeklyLimit.allCases {
            guard let value = requested[limit], !limit.accepts(value) else { continue }
            let range = limit.allowedRange
            let steps = limit.step == 1 ? "" : " in steps of \(limit.step)"
            throw ValidationError(
                "--\(limit.commandName) accepts \(range.lowerBound) to \(range.upperBound)\(steps)."
            )
        }
    }

    func run() throws {
        let now = Date()
        let outcome = try perform(
            store: .production(), coordinator: ExternalPreferencesCoordinator(), now: now,
            locked: LimitsWrite.observedLock(at: now)
        ) { summary in
            try CLIConfirmation.ask(
                summary,
                question: "Save this change?",
                yes: yes,
                options: options
            )
        }
        try LimitsWrite.report(
            outcome,
            unchanged: "The limits already have these values.",
            options: options
        )
    }

    func perform(
        store: CurfewSettingsStore, coordinator: ExternalPreferencesCoordinator, now: Date,
        locked: Bool, policy: WeeklyLimitPolicy = WeeklyLimitPolicy(),
        confirm: (String) throws -> Bool
    ) throws -> LimitsWrite.Outcome {
        let settings = try LimitsWrite.load(from: store)
        let next = WeeklyLimit.allCases.reduce(settings) { next, limit in
            guard let value = requested[limit] else { return next }
            return policy.request(limit, value: value, in: next, at: now)
        }
        return try LimitsWrite.save(
            LimitsWrite.Outcome(before: settings, after: next, dryRun: dryRun), locked: locked,
            store: store, coordinator: coordinator, confirm: confirm
        )
    }
}

/// Withdraws waiting raises, keeping each value in force, as the Keep button
/// beside a waiting limit does in Curfew Settings.
struct LimitsCancelCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "cancel",
        abstract: "Withdraw waiting raises and keep the limits in force."
    )

    @Argument(help: "Limits to keep: \(WeeklyLimit.commandNames). Omit to withdraw every raise.")
    var limits: [String] = []
    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(name: [.long, .customShort("y")], help: "Save without asking for confirmation.")
    var yes = false
    @OptionGroup var options: CLIOptions

    mutating func validate() throws {
        _ = try selectedLimits()
    }

    func selectedLimits() throws -> [WeeklyLimit] {
        guard !limits.isEmpty else { return WeeklyLimit.allCases }
        let names = Set(limits.map { $0.lowercased() })
        let selected = WeeklyLimit.allCases.filter { names.contains($0.commandName) }
        guard selected.count == names.count else {
            throw ValidationError("Enter limits by name: \(WeeklyLimit.commandNames).")
        }
        return selected
    }

    func run() throws {
        let now = Date()
        let outcome = try perform(
            store: .production(), coordinator: ExternalPreferencesCoordinator(), now: now,
            locked: LimitsWrite.observedLock(at: now)
        ) { summary in
            try CLIConfirmation.ask(
                summary,
                question: "Withdraw these raises?",
                yes: yes,
                options: options
            )
        }
        try LimitsWrite.report(outcome, unchanged: "No raise is waiting.", options: options)
    }

    func perform(
        store: CurfewSettingsStore, coordinator: ExternalPreferencesCoordinator, now: Date,
        locked: Bool, policy: WeeklyLimitPolicy = WeeklyLimitPolicy(),
        confirm: (String) throws -> Bool
    ) throws -> LimitsWrite.Outcome {
        let settings = try LimitsWrite.load(from: store)
        let next = try selectedLimits().reduce(settings) { next, limit in
            guard next.pendingLimitChange(for: limit) != nil else { return next }
            return policy.request(limit, value: next[limit], in: next, at: now)
        }
        return try LimitsWrite.save(
            LimitsWrite.Outcome(before: settings, after: next, dryRun: dryRun), locked: locked,
            store: store, coordinator: coordinator, confirm: confirm
        )
    }
}
