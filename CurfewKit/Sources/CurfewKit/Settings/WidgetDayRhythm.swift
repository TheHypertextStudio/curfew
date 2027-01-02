import Foundation

/// One day's entry in the `.systemLarge` desktop widget's week rhythm strip.
/// Kept in `CurfewKit` so the app, widget extension, and unit tests share one
/// Swift 6 `Sendable` wire shape.
public nonisolated struct WidgetDayRhythm: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case respected
        case extended
        case overridden
        case today
        case dayOff
        case upcoming
    }

    public let weekdayShort: String
    public let outcome: Outcome
    public let fillRatio: Double
    public let endLabel: String?

    public init(
        weekdayShort: String,
        outcome: Outcome,
        fillRatio: Double,
        endLabel: String? = nil
    ) {
        self.weekdayShort = weekdayShort
        self.outcome = outcome
        self.fillRatio = min(1, max(0, fillRatio))
        self.endLabel = endLabel
    }

    /// Calm summary line counting evenings respected out of recorded workdays.
    public static func summaryLine(
        for days: [WidgetDayRhythm],
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let recorded = days.filter {
            $0.outcome == .respected || $0.outcome == .extended || $0.outcome == .overridden
        }
        guard !recorded.isEmpty else {
            return String(
                localized: "Week in progress",
                locale: locale,
                comment: "Large widget summary before any evening is recorded."
            )
        }
        let respected = recorded.filter { $0.outcome == .respected }.count
        return String(
            localized: "\(respected) of \(recorded.count) evenings respected",
            locale: locale,
            comment: "Large widget calm weekly summary line."
        )
    }

    /// Realistic sample week shown inside the macOS Widget Gallery preview.
    public static let placeholderWeek: [WidgetDayRhythm] = [
        WidgetDayRhythm(
            weekdayShort: "Mon",
            outcome: .respected,
            fillRatio: 0.92,
            endLabel: "5:54"
        ),
        WidgetDayRhythm(weekdayShort: "Tue", outcome: .respected, fillRatio: 1.0, endLabel: "6:00"),
        WidgetDayRhythm(weekdayShort: "Wed", outcome: .extended, fillRatio: 0.86, endLabel: "6:15"),
        WidgetDayRhythm(
            weekdayShort: "Thu",
            outcome: .respected,
            fillRatio: 0.96,
            endLabel: "5:58"
        ),
        WidgetDayRhythm(weekdayShort: "Fri", outcome: .today, fillRatio: 0.72, endLabel: "Live"),
        WidgetDayRhythm(weekdayShort: "Sat", outcome: .dayOff, fillRatio: 0.0, endLabel: "Off"),
        WidgetDayRhythm(weekdayShort: "Sun", outcome: .dayOff, fillRatio: 0.0, endLabel: "Off")
    ]
}
