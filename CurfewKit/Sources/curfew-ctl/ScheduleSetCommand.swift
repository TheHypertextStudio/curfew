import ArgumentParser
import CurfewKit
import Darwin
import Foundation

/// Edits the saved schedule directly. The running app adopts the write on its
/// next tick, so the CLI works without the app's window or consent sheet while
/// the same cooldown rules still decide when the edit takes effect.
struct ScheduleSetCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Change lock, unlock, or day-off rules for one or more weekdays.",
        discussion: """
        Edits build on any pending change. Tightening takes effect at the next midnight. \
        Loosening any day waits 24 hours, as it does in Curfew Settings.
        """
    )

    @Argument(help: "Weekdays such as monday tuesday, or all.") var weekdays: [String]
    @Option(name: .customLong("lock"), help: "Lock time in 24-hour HH:MM.") var lockTime: String?
    @Option(name: .customLong("unlock"), help: "Unlock time in 24-hour HH:MM.")
    var unlockTime: String?
    @Option(name: .customLong("day-off"), help: "Set the day off to true or false.")
    var dayOff: Bool?
    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(name: [.long, .customShort("y")], help: "Save without asking for confirmation.")
    var yes = false
    @OptionGroup var options: CLIOptions

    mutating func validate() throws {
        _ = try selectedWeekdays()
        guard lockTime != nil || unlockTime != nil || dayOff != nil else {
            throw ValidationError("Pass --lock, --unlock, or --day-off.")
        }
        for time in [lockTime, unlockTime].compactMap(\.self) where Self.minutes(time) == nil {
            throw ValidationError("Enter a 24-hour time in HH:MM, such as 22:00.")
        }
    }

    func run() throws {
        let store = CurfewSettingsStore.production()
        let settings = try store.loadChecked()
        guard settings.hasCompletedInitialSetup else {
            throw CLIError(
                "state.unavailable", "Open Curfew and complete setup before editing the schedule.",
                exitStatus: 69
            )
        }
        let enabled = AutomaticScheduleConsentPolicy.isEnabled(
            savedConsent: store.loadAutomaticScheduleConsent(),
            hasCompletedInitialSetup: settings.hasCompletedInitialSetup, flavor: .current
        )
        let now = Date()
        let next = try plan(settings: settings, automaticScheduleEnabled: enabled, now: now)
        let changed = next != settings
        let saved = try changed && !dryRun && confirm(settings: settings, next: next)
        if saved {
            try commit(next, replacing: settings, store: store, now: now)
        }
        try report(settings: settings, next: next, changed: changed, saved: saved)
    }

    func plan(
        settings: CurfewSettings, automaticScheduleEnabled: Bool, now: Date,
        policy: SchedulePolicyEngine = SchedulePolicyEngine()
    ) throws -> CurfewSettings {
        let days = try selectedWeekdays()
        let base = ScheduleEdit.base(of: settings)
        if let day = days.first(where: { base.rule(for: $0).mode != .time }) {
            throw CLIError(
                "state.unavailable",
                "\(day.shortName) uses an hours limit. Use Curfew Settings to edit that day.",
                exitStatus: 69
            )
        }
        return ScheduleEdit.propose(
            on: settings, automaticScheduleEnabled: automaticScheduleEnabled,
            policy: policy, now: now
        ) { schedule in
            for day in days {
                var rule = schedule.rule(for: day)
                if let lock = lockTime.flatMap(Self.minutes) {
                    rule.lockMinutes = lock
                }
                if let unlock = unlockTime.flatMap(Self.minutes) {
                    rule.unlockMinutes = unlock
                }
                if let dayOff {
                    rule.isDayOff = dayOff
                }
                schedule.rules[day] = rule
            }
        }
    }

    private func confirm(settings: CurfewSettings, next: CurfewSettings) throws -> Bool {
        if yes {
            return true
        }
        guard !options.json, !options.noInput,
              isatty(STDIN_FILENO) == 1, isatty(STDERR_FILENO) == 1 else {
            throw ValidationError("Pass --yes to save without a terminal prompt.")
        }
        CLIText.diagnostic(Self.summary(from: settings, to: next) + "\nSave this change? [y/N]")
        return ["y", "yes"].contains(readLine()?.lowercased() ?? "")
    }

    private func commit(
        _ next: CurfewSettings, replacing settings: CurfewSettings,
        store: CurfewSettingsStore, now: Date
    ) throws {
        do {
            try store.commitSchedule(next, replacing: settings, request: nil, at: now)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            throw CLIError(
                "state.unavailable", "Open Curfew once before editing the schedule.",
                exitStatus: 69
            )
        } catch let error as CocoaError where error.code == .fileWriteUnknown {
            throw CLIError(
                "state.changed", "The schedule changed while this command ran.",
                action: "Run the command again to edit the latest schedule.", exitStatus: 75
            )
        }
    }

    private func report(
        settings: CurfewSettings, next: CurfewSettings, changed: Bool, saved: Bool
    ) throws {
        if options.json {
            try CLIOutput.printJSON(Self.jsonObject(
                result: saved || dryRun ? next : settings,
                changed: changed, saved: saved, dryRun: dryRun
            ))
            return
        }
        let message = if !changed {
            "The schedule already has these rules."
        } else if saved {
            "Saved.\n" + Self.summary(from: settings, to: next)
        } else if dryRun {
            "Dry run. Nothing was saved.\n" + Self.summary(from: settings, to: next)
        } else {
            "Nothing was saved."
        }
        try CLIText.print(message, title: "Schedule", options: options)
    }

    /// The schedule a `--json` caller would see from `schedule show` after
    /// this command, plus whether anything changed and was saved.
    static func jsonObject(
        result: CurfewSettings, changed: Bool, saved: Bool, dryRun: Bool
    ) throws -> [String: Any] {
        var object = try JSONSerialization.jsonObject(with: ScheduleCommand.jsonData(
            settings: result, automaticScheduleEnabled: true
        )) as? [String: Any] ?? [:]
        for key in ["schema_version", "status", "automatic_schedule_enabled"] {
            object.removeValue(forKey: key)
        }
        object["changed"] = changed
        object["saved"] = saved
        object["dry_run"] = dryRun
        return object
    }

    static func summary(from settings: CurfewSettings, to next: CurfewSettings) -> String {
        let before = ScheduleEdit.base(of: settings)
        let after = ScheduleEdit.base(of: next)
        let lines = zip(Weekday.allCases, after.reviewLines).filter { day, _ in
            before.rule(for: day) != after.rule(for: day)
        }.map { "  \($0.1)" }
        let when = if let pending = next.pendingScheduleChange {
            "Takes effect \(pending.effectiveAt.formatted(date: .abbreviated, time: .shortened))" +
                (pending.classification == .weaker ? " after the 24-hour wait." : ".")
        } else {
            "Takes effect now."
        }
        return (lines.isEmpty ? ["  The pending change is cancelled."] : lines)
            .joined(separator: "\n") + "\n" + when
    }

    func selectedWeekdays() throws -> [Weekday] {
        var days: [Weekday] = []
        for name in weekdays.map({ $0.lowercased() }) {
            if name == "all" {
                days.append(contentsOf: Weekday.allCases)
            } else if let day = Weekday.allCases.first(where: { String(describing: $0) == name }) {
                days.append(day)
            } else {
                throw ValidationError("Enter full weekday names, such as monday, or all.")
            }
        }
        guard !days.isEmpty else { throw ValidationError("Enter at least one weekday, or all.") }
        return Weekday.allCases.filter(days.contains)
    }

    static func minutes(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts.allSatisfy({ part in
                  part.utf8.count == 2 && part.utf8.allSatisfy { (48 ... 57).contains($0) }
              }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              hour < 24, minute < 60 else { return nil }
        return hour * 60 + minute
    }
}
