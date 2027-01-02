import CurfewKit
import Foundation

/// Maps seven days of `JournalDayRecord` history and the active
/// `WeeklySchedule` into calm ``WidgetDayRhythm`` entries for the Large widget.
enum WidgetWeekRhythmBuilder {
    static func build(
        now: Date,
        records: [JournalDayRecord],
        schedule: WeeklySchedule,
        todayProgress: Double,
        calendar: Calendar = .autoupdatingCurrent,
        locale: Locale = .autoupdatingCurrent
    ) -> [WidgetDayRhythm] {
        let weekStart = startOfWeek(containing: now, calendar: calendar)
        let todayStart = calendar.startOfDay(for: now)
        let byDay = Dictionary(
            records.map { (calendar.startOfDay(for: $0.day), $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        return (0 ..< 7).compactMap { offset -> WidgetDayRhythm? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: weekStart) else {
                return nil
            }
            let dayStart = calendar.startOfDay(for: date)
            let weekday = Weekday(from: dayStart, calendar: calendar)
            let label = weekday.localizedShortName(in: locale)
            let rule = schedule.rule(for: weekday)
            if dayStart == todayStart {
                return WidgetDayRhythm(
                    weekdayShort: label,
                    outcome: rule.isDayOff ? .dayOff : .today,
                    fillRatio: rule.isDayOff ? 0 : min(1, max(0.08, todayProgress)),
                    endLabel: rule.isDayOff
                        ? String(localized: "Off", locale: locale, comment: "Day off short label.")
                        : String(localized: "Live", locale: locale, comment: "Today bar label.")
                )
            }
            if rule.isDayOff {
                return WidgetDayRhythm(
                    weekdayShort: label,
                    outcome: .dayOff,
                    fillRatio: 0,
                    endLabel: String(localized: "Off", locale: locale, comment: "Day off label.")
                )
            }
            if dayStart > todayStart {
                return WidgetDayRhythm(
                    weekdayShort: label, outcome: .upcoming, fillRatio: 0, endLabel: nil
                )
            }
            return pastWorkday(
                label: label,
                record: byDay[dayStart],
                calendar: calendar,
                locale: locale
            )
        }
    }

    private static func pastWorkday(
        label: String,
        record: JournalDayRecord?,
        calendar: Calendar,
        locale: Locale
    ) -> WidgetDayRhythm {
        guard let record else {
            return WidgetDayRhythm(
                weekdayShort: label, outcome: .upcoming, fillRatio: 0, endLabel: nil
            )
        }
        let endLabel = record.ending.map {
            compactTime($0.stoppedAt, calendar: calendar, locale: locale)
        }
        if record.overrideCount > 0 {
            return WidgetDayRhythm(
                weekdayShort: label, outcome: .overridden, fillRatio: 0.72, endLabel: endLabel
            )
        }
        if record.extensionCount > 0 {
            return WidgetDayRhythm(
                weekdayShort: label, outcome: .extended, fillRatio: 0.86, endLabel: endLabel
            )
        }
        if record.ending != nil {
            return WidgetDayRhythm(
                weekdayShort: label, outcome: .respected, fillRatio: 0.96, endLabel: endLabel
            )
        }
        return WidgetDayRhythm(
            weekdayShort: label, outcome: .upcoming, fillRatio: 0, endLabel: nil
        )
    }

    private static func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: dayStart)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -offset, to: dayStart) ?? dayStart
    }

    private static func compactTime(
        _ date: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        var formatter = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        return date.formatted(formatter)
            .replacingOccurrences(of: " AM", with: "")
            .replacingOccurrences(of: " PM", with: "")
    }
}
