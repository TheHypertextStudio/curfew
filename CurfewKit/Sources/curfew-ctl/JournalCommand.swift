import ArgumentParser
import CurfewKit
import Darwin
import Foundation

/// Reads the Journal: one record per working day, built by the same
/// ``JournalDayBuilder`` the app's Journal and Today use, so the terminal and
/// the app never disagree about how a day ended.
struct JournalCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "journal",
        abstract: "Show or export the Journal: how each day ended and what it was for.",
        subcommands: [JournalShowCommand.self, JournalExportCommand.self],
        defaultSubcommand: JournalShowCommand.self
    )
}

/// The Journal's day range: a number of days counting today, or every day
/// since a start date.
struct JournalRange: ParsableArguments {
    @Option(help: "Number of days to include, counting today.")
    var days: Int?

    @Option(help: "First day to include, as YYYY-MM-DD.")
    var since: String?

    mutating func validate() throws {
        if let days, days < 1 {
            throw ValidationError("--days must be at least 1.")
        }
        if days != nil, since != nil {
            throw ValidationError("Use either --days or --since.")
        }
        if let since, Self.day(since, calendar: .current) == nil {
            throw ValidationError("--since must be a date in YYYY-MM-DD form.")
        }
    }

    func range(now: Date, calendar: Calendar, defaultDays: Int) -> ClosedRange<Date> {
        let today = calendar.startOfDay(for: now)
        let start = since.flatMap { Self.day($0, calendar: calendar) }
            ?? calendar.date(byAdding: .day, value: -((days ?? defaultDays) - 1), to: today)
            ?? today
        return min(start, now) ... now
    }

    static func day(_ text: String, calendar: Calendar) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: text).map { calendar.startOfDay(for: $0) }
    }
}

struct JournalShowCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show recent Journal days. Defaults to the last seven days."
    )

    @OptionGroup var window: JournalRange
    @OptionGroup var options: CLIOptions

    func range(now: Date, calendar: Calendar) -> ClosedRange<Date> {
        window.range(now: now, calendar: calendar, defaultDays: 7)
    }

    func run() throws {
        let calendar = Calendar.current
        let records = try JournalLog.records(in: range(now: Date(), calendar: calendar))
        if options.json {
            try CLIOutput.printJSON(JournalOutput.object(records, calendar: calendar))
        } else {
            try CLIText.print(
                JournalOutput.plain(records, calendar: calendar),
                title: "Journal",
                options: options,
                page: true
            )
        }
    }
}

struct JournalExportCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "export",
        abstract: "Export Journal days as CSV or JSON. Defaults to the last 30 days.",
        discussion: "Prints to standard output unless --output names a new file."
    )

    @OptionGroup var window: JournalRange
    @Option(help: "Export format: csv or json.")
    var format = "csv"
    @Option(help: "Write to this new file instead of standard output.")
    var output: String?
    @OptionGroup var options: CLIOptions

    mutating func validate() throws {
        guard ["csv", "json"].contains(format) else {
            throw ValidationError("--format must be csv or json.")
        }
    }

    func range(now: Date, calendar: Calendar) -> ClosedRange<Date> {
        window.range(now: now, calendar: calendar, defaultDays: 30)
    }

    func run() throws {
        let calendar = Calendar.current
        let records = try JournalLog.records(in: range(now: Date(), calendar: calendar))
        guard let output else {
            try print(document(records, calendar: calendar))
            return
        }
        try write(records, calendar: calendar)
        if options.json {
            try CLIOutput.printJSON(["path": output, "format": format, "days": records.count])
        } else {
            try CLIText.print(
                "Exported \(records.count) Journal days to \(output).",
                title: "Journal export",
                options: options
            )
        }
    }

    func document(_ records: [JournalDayRecord], calendar: Calendar) throws -> String {
        if format == "json" {
            let data = try CLIOutput.data(JournalOutput.object(records, calendar: calendar))
            return String(bytes: data, encoding: .utf8) ?? "{}"
        }
        return JournalOutput.csv(records, calendar: calendar)
    }

    func write(_ records: [JournalDayRecord], calendar: Calendar) throws {
        guard let output else { return }
        let path = (output as NSString).expandingTildeInPath
        let data = try Data(document(records, calendar: calendar).utf8)
        let descriptor = Darwin.open(
            path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else {
            guard errno == EEXIST else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            throw CLIError(
                "usage.invalid_arguments",
                "\(path) already exists.",
                action: "Choose a new file name. Curfew never replaces an existing export.",
                exitStatus: 64
            )
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
    }
}

/// Reads the three logs the Journal folds together. A missing log means the
/// app has not recorded that kind of fact yet, which is an empty Journal
/// rather than an error.
enum JournalLog {
    static func records(
        in range: ClosedRange<Date>,
        calendar: Calendar = .current
    ) throws -> [JournalDayRecord] {
        try records(
            in: range,
            activity: openActivityStore(),
            reflections: openReflectionStore(),
            overrides: CurfewSettingsStore.production().loadOverrideEvents(),
            calendar: calendar
        )
    }

    static func records(
        in range: ClosedRange<Date>,
        activity: ActivityStore?,
        reflections: ReflectionStore?,
        overrides: [OverrideEvent],
        calendar: Calendar
    ) throws -> [JournalDayRecord] {
        // A day either side keeps late evenings and their day ends whole, as
        // the app's Journal reads them.
        let padded = range.lowerBound.addingTimeInterval(-86400) ... range.upperBound
            .addingTimeInterval(86400)
        let records = try JournalDayBuilder.records(
            events: activity?.events(in: padded) ?? [],
            reflections: reflections?.reflections(in: padded) ?? [],
            overrideLog: overrides.filter { padded.contains($0.timestamp) },
            calendar: calendar
        )
        let first = calendar.startOfDay(for: range.lowerBound)
        return records.filter { $0.day >= first && $0.day <= range.upperBound }
    }
}
