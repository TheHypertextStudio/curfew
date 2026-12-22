import Foundation

/// Converts minutes-from-midnight to `"HH:MM"` format. A time saved past
/// midnight (1440 or more) shows as its clock time.
public func minutesToHHMM(_ minutes: Int) -> String {
    let clock = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", clock / 60, clock % 60)
}

/// Returns the stable ASCII token for `phase` used in plain-text and JSON output.
public func phaseName(_ phase: EnforcementPhase) -> String {
    switch phase {
    case .working: "working"
    case .warning: "warning"
    case .locked: "locked"
    case .dayOff: "day_off"
    }
}

/// Shared `Calendar` helpers used by CurfewKit consumers (CLI, widget,
/// app). Kept here so every surface computes week starts the same way.
public extension Calendar {
    /// Monday-aligned week start for `date`. Matches the calculation used in
    /// `ActivityRollups.weeklyRollup` so budget counts agree with the app UI.
    func startOfWeek(for date: Date) -> Date {
        var components = dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        components.weekday = firstWeekday
        return self.date(from: components) ?? startOfDay(for: date)
    }

    /// The start of the latest `weekday` on or before `date`, which is when a
    /// weekly budget last reset. Returns `nil` when calendar arithmetic fails
    /// for the whole week, so a caller never resets a budget on a guess.
    func startOfMostRecent(_ weekday: Weekday, onOrBefore date: Date) -> Date? {
        let startOfToday = startOfDay(for: date)
        return (0 ... 6).lazy
            .compactMap { self.date(byAdding: .day, value: -$0, to: startOfToday) }
            .first { component(.weekday, from: $0) == weekday.rawValue }
    }
}
