import ArgumentParser
import CurfewKit
import Foundation

/// Edits the saved schedule directly. The running app adopts the write on its
/// next tick, so the CLI works without the app's window or consent sheet while
/// the same cooldown rules still decide when the edit takes effect.
struct ScheduleSetCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Change weekday rules, or apply a preset to the whole week.",
        discussion: """
        Edits build on any pending change. Tightening takes effect at the next midnight. \
        Loosening any day waits 24 hours, as it does in Curfew Settings.
        """
    )

    @Argument(help: "Weekdays such as monday tuesday, or all.") var weekdays: [String] = []
    @Option(name: .customLong("lock"), help: "Lock time in 24-hour HH:MM.") var lockTime: String?
    @Option(name: .customLong("unlock"), help: "Unlock time in 24-hour HH:MM.")
    var unlockTime: String?
    @Option(name: .customLong("day-off"), help: "Set the day off to true or false.")
    var dayOff: Bool?
    @Option(
        help: "Lock at curfew (time), after hours worked (hours), or at whichever comes first (combined)."
    )
    var mode: String?
    @Option(help: "Work-hour limit from 1 to 16, such as 8 or 7.5.") var hours: String?
    @Option(help: "Replace the week with \(SchedulePreset.commandNames).") var preset: String?
    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(name: [.long, .customShort("y")], help: "Save without asking for confirmation.")
    var yes = false
    @OptionGroup var options: CLIOptions

    mutating func validate() throws {
        if preset != nil {
            guard weekdays.isEmpty, lockTime == nil, unlockTime == nil, dayOff == nil,
                  mode == nil, hours == nil else {
                throw ValidationError(
                    "--preset replaces the whole week. Pass it without weekdays or day options."
                )
            }
            _ = try selectedPreset()
            return
        }
        _ = try selectedWeekdays()
        guard lockTime != nil || unlockTime != nil || dayOff != nil || mode != nil || hours != nil
        else {
            throw ValidationError("Pass --lock, --unlock, --day-off, --mode, --hours, or --preset.")
        }
        for time in [lockTime, unlockTime].compactMap(\.self) where Self.minutes(time) == nil {
            throw ValidationError("Enter a 24-hour time in HH:MM, such as 22:00.")
        }
        _ = try selectedMode()
        _ = try hoursLimitMinutes()
    }

    func run() throws {
        let store = CurfewSettingsStore.production()
        let state = try ScheduleWrite.load(from: store)
        let now = Date()
        let next = try plan(
            settings: state.settings, automaticScheduleEnabled: state.automaticScheduleEnabled,
            now: now
        )
        let outcome = try ScheduleWrite.save(
            ScheduleWrite.Outcome(before: state.settings, after: next, dryRun: dryRun),
            store: store, coordinator: ExternalPreferencesCoordinator(), now: now
        ) { summary in
            try CLIConfirmation.ask(
                summary,
                question: "Save this change?",
                yes: yes,
                options: options
            )
        }
        try ScheduleWrite.report(
            outcome, unchanged: "The schedule already has these rules.", options: options
        )
    }

    func plan(
        settings: CurfewSettings, automaticScheduleEnabled: Bool, now: Date,
        policy: SchedulePolicyEngine = SchedulePolicyEngine()
    ) throws -> CurfewSettings {
        if let preset = try selectedPreset() {
            return ScheduleEdit.replacing(
                settings, with: preset.schedule,
                automaticScheduleEnabled: automaticScheduleEnabled, policy: policy, now: now
            )
        }
        let days = try selectedWeekdays()
        let mode = try selectedMode()
        let hoursLimit = try hoursLimitMinutes()
        let base = ScheduleEdit.base(of: settings)
        if hoursLimit != nil,
           let day = days.first(where: { (mode ?? base.rule(for: $0).mode) == .time }) {
            throw CLIError(
                "usage.invalid_arguments",
                "\(day.shortName) locks at curfew, so it has no work-hour limit.",
                action: "Add --mode hours or --mode combined to lock after hours worked.",
                exitStatus: 64
            )
        }
        return ScheduleEdit.propose(
            on: settings, automaticScheduleEnabled: automaticScheduleEnabled,
            policy: policy, now: now
        ) { schedule in
            for day in days {
                schedule.rules[day] = edited(
                    schedule.rule(for: day), mode: mode, hoursLimit: hoursLimit
                )
            }
        }
    }

    private func edited(_ rule: DayRule, mode: CurfewMode?, hoursLimit: Int?) -> DayRule {
        var rule = rule
        if let lock = lockTime.flatMap(Self.minutes) {
            rule.lockMinutes = lock
        }
        if let unlock = unlockTime.flatMap(Self.minutes) {
            rule.unlockMinutes = unlock
        }
        if let dayOff {
            rule.isDayOff = dayOff
        }
        if let mode {
            rule.mode = mode
            if mode != .time, rule.hoursLimitMinutes == nil {
                rule.hoursLimitMinutes = DayRule.defaultHoursLimitMinutes
            }
        }
        if let hoursLimit {
            rule.hoursLimitMinutes = hoursLimit
        }
        return rule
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

    func selectedMode() throws -> CurfewMode? {
        switch mode?.lowercased() {
        case nil: return nil
        case "time": return .time
        case "hours": return .hours
        case "combined", "both": return .combined
        default: throw ValidationError("Enter --mode time, hours, or combined.")
        }
    }

    /// Settings steps work hours by the half hour; the terminal accepts any
    /// whole number of minutes inside the same range.
    func hoursLimitMinutes() throws -> Int? {
        guard let hours else { return nil }
        let bounds = Double(DayRule.hoursLimitRange.lowerBound) ...
            Double(DayRule.hoursLimitRange.upperBound)
        guard let value = Double(hours), value.isFinite,
              bounds.contains(value * 60), (value * 60 - (value * 60).rounded()).magnitude < 0.0001
        else {
            throw ValidationError(
                "Enter work hours from 1 to 16 in whole minutes, such as 8 or 7.5."
            )
        }
        return Int((value * 60).rounded())
    }

    func selectedPreset() throws -> SchedulePreset? {
        guard let preset else { return nil }
        guard let match = SchedulePreset.allCases.first(where: {
            $0.commandName == preset.lowercased()
        }) else {
            throw ValidationError("Enter --preset \(SchedulePreset.commandNames).")
        }
        return match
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

extension SchedulePreset {
    /// The name `schedule set --preset` accepts.
    var commandName: String {
        switch self {
        case .nineToFive: "nine-to-five"
        case .startupHours: "startup-hours"
        case .halfDay: "half-day"
        }
    }

    static var commandNames: String {
        let names = allCases.map(\.commandName)
        return names.dropLast().joined(separator: ", ") + ", or " + (names.last ?? "")
    }
}
