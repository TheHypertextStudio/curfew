import CurfewKit
import Foundation

/// Locale-aware wording for the Journal: durations, clock times, days,
/// period names and the curfew-relative phrases the prototype uses.
///
/// Times always come from the locale's formatter, never a fixed 24-hour
/// string. Durations use the compact "1h 15m" form the prototype uses.
struct JournalFormat {
    let calendar: Calendar
    let locale: Locale

    init(calendar: Calendar = .current, locale: Locale = .current) {
        var calendar = calendar
        calendar.locale = locale
        self.calendar = calendar
        self.locale = locale
    }

    // MARK: - Numbers

    /// "45m", "1h", "1h 15m". The sign is dropped; callers say early or over.
    func duration(_ minutes: Int) -> String {
        let total = abs(minutes)
        if total == 0 {
            return Duration.seconds(0).formatted(
                .units(allowed: [.minutes], width: .narrow).locale(locale)
            )
        }
        return Duration.seconds(total * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(locale)
        )
    }

    /// A share as a whole percentage, rounded half up like the prototype.
    func percent(_ rate: Double) -> String {
        let rounded = Double(JournalFormat.roundHalfUp(rate * 100)) / 100
        return rounded.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// One decimal place, for the readiness average.
    func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// "1 day", "3 days".
    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : plural ?? singular + "s")"
    }

    static func roundHalfUp(_ value: Double) -> Int {
        Int((value + 0.5).rounded(.down))
    }

    // MARK: - Curfew-relative phrases

    /// "18m before curfew", "45m over", "at curfew".
    func relative(_ offset: Int) -> String {
        if offset < 0 {
            return String(
                localized: "\(duration(offset)) before curfew",
                comment: "Journal offset before curfew."
            )
        }
        if offset > 0 {
            return String(
                localized: "\(duration(offset)) over",
                comment: "Journal offset after curfew."
            )
        }
        return String(localized: "at curfew", comment: "Journal offset exactly at curfew.")
    }

    /// "18m early", "45m over", "At curfew".
    func relativeShort(_ offset: Int) -> String {
        if offset < 0 {
            return String(
                localized: "\(duration(offset)) early",
                comment: "Short journal offset before curfew."
            )
        }
        if offset > 0 {
            return String(
                localized: "\(duration(offset)) over",
                comment: "Short journal offset after curfew."
            )
        }
        return String(localized: "At curfew", comment: "Short journal label exactly at curfew.")
    }

    /// A chart tick, where positive values are minutes early.
    func tickLabel(_ value: Int) -> String {
        if value == 0 {
            return String(localized: "Curfew", comment: "Chart tick at curfew.")
        }
        return value > 0
            ? String(
                localized: "\(duration(value)) early",
                comment: "Short journal offset before curfew."
            )
            : String(
                localized: "\(duration(value)) over",
                comment: "Short journal offset after curfew."
            )
    }

    // MARK: - Dates

    private func style() -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// The locale's short time, "5:42 PM".
    func clock(_ date: Date) -> String {
        Date.FormatStyle(
            date: .omitted, time: .shortened,
            locale: locale, calendar: calendar, timeZone: calendar.timeZone
        )
        .format(date)
        .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// "Tue, Nov 10".
    func shortDay(_ date: Date) -> String {
        style().weekday(.abbreviated).month(.abbreviated).day().format(date)
    }

    /// "Nov 9".
    func monthDay(_ date: Date) -> String {
        style().month(.abbreviated).day().format(date)
    }

    /// "9".
    func dayNumber(_ date: Date) -> String {
        style().day().format(date)
    }

    /// "Mon".
    func weekdayShort(_ date: Date) -> String {
        let index = calendar.component(.weekday, from: date) - 1
        return calendar.shortStandaloneWeekdaySymbols[index]
    }

    /// "Mon", for a weekday rather than a date.
    func weekdayShort(_ weekday: Weekday) -> String {
        calendar.shortStandaloneWeekdaySymbols[weekday.rawValue - 1]
    }

    /// "Tuesdays".
    func weekdayPlural(_ weekday: Weekday) -> String {
        switch weekday {
        case .monday: String(localized: "Mondays", comment: "Plural weekday label.")
        case .tuesday: String(localized: "Tuesdays", comment: "Plural weekday label.")
        case .wednesday: String(localized: "Wednesdays", comment: "Plural weekday label.")
        case .thursday: String(localized: "Thursdays", comment: "Plural weekday label.")
        case .friday: String(localized: "Fridays", comment: "Plural weekday label.")
        case .saturday: String(localized: "Saturdays", comment: "Plural weekday label.")
        case .sunday: String(localized: "Sundays", comment: "Plural weekday label.")
        }
    }

    /// "Mar", for the year grid's month labels.
    func monthShort(_ date: Date) -> String {
        style().month(.abbreviated).format(date)
    }

    // MARK: - Periods

    /// "Nov 9 to 13", "Nov 30 to Dec 4", "October 2026", "2026". A week is
    /// labelled by its first and last working days.
    func periodLabel(
        _ period: JournalPeriod,
        workingWeekdays: Set<Weekday>,
        recordedDays: [Date] = []
    ) -> String {
        switch period.range {
        case .week:
            let days = (0 ..< 7).compactMap {
                calendar.date(byAdding: .day, value: $0, to: period.interval.start)
            }
            let recorded = Set(recordedDays.map { calendar.startOfDay(for: $0) })
            let working = days.filter { day in
                recorded.contains(calendar.startOfDay(for: day))
                    || Weekday(rawValue: calendar.component(.weekday, from: day))
                    .map(workingWeekdays.contains) ?? false
            }
            let first = working.first ?? days.first ?? period.interval.start
            let last = working.last ?? days.last ?? period.interval.start
            let sameMonth = calendar.component(.month, from: first)
                == calendar.component(.month, from: last)
            let startLabel = monthDay(first)
            let endLabel = sameMonth ? dayNumber(last) : monthDay(last)
            return String(
                localized: "\(startLabel) to \(endLabel)",
                comment: "Date range label for a journal week."
            )
        case .month:
            return style().month(.wide).year().format(period.interval.start)
        case .year:
            return style().year().format(period.interval.start)
        }
    }

    /// How the comparison sentence names the previous period: "the week
    /// before", "September". Year range has no comparison.
    func previousName(_ period: JournalPeriod) -> String? {
        switch period.range {
        case .week:
            String(localized: "the week before", comment: "Comparison label for the previous week.")
        case .month:
            style().month(.wide).format(period.previous(calendar: calendar).interval.start)
        case .year:
            nil
        }
    }

    /// "this week", for sentences about the shown period.
    static func periodNoun(_ range: JournalRange) -> String {
        switch range {
        case .week: String(localized: "this week", comment: "Current week noun phrase.")
        case .month: String(localized: "this month", comment: "Current month noun phrase.")
        case .year: String(localized: "this year", comment: "Current year noun phrase.")
        }
    }

    /// The last day a period covers that has happened, "Nov 13".
    func lastDayLabel(_ period: JournalPeriod, today: Date) -> String {
        let end = calendar.date(byAdding: .day, value: -1, to: period.interval.end)
            ?? period.interval.end
        return monthDay(min(end, calendar.startOfDay(for: today)))
    }
}

/// Sentences about how days ended. A clause whose count is zero is left
/// out, "all" is said plainly, and when no day ended early the sentence
/// leads with what did happen.
enum JournalCountWords {
    /// "You stopped before curfew on 3 of 5 days. The lock ended 2."
    static func headline(early: Int, lock: Int, over: Int) -> String {
        let total = early + lock + over
        guard early > 0 else { return withoutEarly(lock: lock, over: over) }
        if early == total {
            return total == 1
                ? String(
                    localized: "You stopped before curfew on your one day.",
                    comment: "Journal headline when sole day stopped early."
                )
                : String(
                    localized: "You stopped before curfew on all \(total) days.",
                    comment: "Journal headline when all days stopped early."
                )
        }
        let dayCount = String(localized: "\(total) day(s)", comment: "Pluralized day count.")
        let lead = String(
            localized: "You stopped before curfew on \(early) of \(dayCount).",
            comment: "Journal headline counting early stops."
        )
        return ([lead] + rest(lock: lock, over: over)).joined(separator: " ")
    }

    /// "You ended 12 days yourself. The lock ended 6. 3 ran over."
    static func endings(early: Int, lock: Int, over: Int) -> String {
        guard early > 0 else { return withoutEarly(lock: lock, over: over) }
        let dayCount = String(localized: "\(early) day(s)", comment: "Pluralized day count.")
        let lead = String(
            localized: "You ended \(dayCount) yourself.",
            comment: "Journal summary counting self-ended days."
        )
        return ([lead] + rest(lock: lock, over: over)).joined(separator: " ")
    }

    private static func rest(lock: Int, over: Int) -> [String] {
        [
            lock > 0 ? String(
                localized: "The lock ended \(lock).",
                comment: "Journal count of days ended by lock."
            ) : nil,
            over > 0 ? String(
                localized: "\(over) ran over.",
                comment: "Journal count of days that ran over."
            ) : nil
        ].compactMap(\.self)
    }

    private static func withoutEarly(lock: Int, over: Int) -> String {
        let total = lock + over
        if over == 0 {
            return total == 1
                ? String(
                    localized: "The lock ended your one day.",
                    comment: "Journal headline when lock ended sole day."
                )
                : String(
                    localized: "The lock ended all \(total) days.",
                    comment: "Journal headline when lock ended all days."
                )
        }
        if lock == 0 {
            return total == 1
                ? String(
                    localized: "Your one day ran over.",
                    comment: "Journal headline when sole day ran over."
                )
                : String(
                    localized: "All \(total) days ran over.",
                    comment: "Journal headline when all days ran over."
                )
        }
        let lockDays = String(localized: "\(lock) day(s)", comment: "Pluralized day count.")
        return String(
            localized: "The lock ended \(lockDays) and \(over) ran over.",
            comment: "Journal headline when no days ended early."
        )
    }
}
