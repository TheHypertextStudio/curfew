import Foundation

public extension Weekday {
    /// Locale-aware abbreviated weekday name for user-facing labels.
    func localizedShortName(in locale: Locale = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let index = rawValue - 1
        guard symbols.indices.contains(index) else { return shortName }
        return symbols[index]
    }
}

/// Locale-aware review text for the weekly schedule, used when asking the
/// person to turn the schedule on and by the command line and assistants.
public extension WeeklySchedule {
    /// ``reviewLines`` with times written in `locale`'s clock format, for
    /// example "Mon, 5:00 PM to 8:00 AM" or "Sat, day off".
    func reviewLines(locale: Locale) -> [String] {
        Weekday.allCases.map { weekday in
            let day = weekday.localizedShortName(in: locale)
            let rule = rule(for: weekday)
            guard !rule.isDayOff else {
                return Self.localized(
                    "\(day), day off",
                    locale: locale,
                    comment: "Weekly schedule review line for a day off."
                )
            }
            let lock = Self.clockText(minutes: rule.lockMinutes, locale: locale)
            let unlock = Self.clockText(minutes: rule.unlockMinutes, locale: locale)
            let limit = rule.hoursLimitMinutes ?? DayRule.defaultHoursLimitMinutes
            let hours = Self.durationText(minutes: limit, locale: locale)
            return switch rule.mode {
            case .time:
                Self.localized(
                    "\(day), \(lock) to \(unlock)",
                    locale: locale,
                    comment: "Weekly schedule review line for a time-based rule."
                )
            case .hours:
                Self.localized(
                    "\(day), after \(hours) of work, to \(unlock)",
                    locale: locale,
                    comment: "Weekly schedule review line for an hours-based rule."
                )
            case .combined:
                Self.localized(
                    "\(day), \(lock) or after \(hours) of work, to \(unlock)",
                    locale: locale,
                    comment: "Weekly schedule review line for a combined rule."
                )
            }
        }
    }

    /// Minutes after midnight as a wall-clock time in `locale`'s format.
    internal static func clockText(minutes: Int, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
            .string(from: Date(timeIntervalSinceReferenceDate: TimeInterval(minutes * 60)))
    }

    /// A work-hours limit such as "8 hours" or "7 hours 30 minutes".
    internal static func durationText(minutes: Int, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute]
        let text = formatter.string(from: TimeInterval(minutes * 60))
            ?? Duration.seconds(minutes * 60).formatted(
                .units(allowed: [.hours, .minutes], width: .wide).locale(locale)
            )
        return text.replacingOccurrences(of: ", ", with: " ")
    }

    private static func localized(
        _ key: String.LocalizationValue,
        locale: Locale,
        comment: StaticString
    ) -> String {
        var resource = LocalizedStringResource(
            key,
            table: "Localizable",
            locale: locale,
            bundle: .atURL(Bundle.module.bundleURL),
            comment: comment
        )
        resource.locale = locale
        return String(localized: resource)
    }
}
