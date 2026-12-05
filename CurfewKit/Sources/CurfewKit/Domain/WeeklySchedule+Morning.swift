import Foundation

public extension WeeklySchedule {
    /// The start of a working day that no curfew unlocked into, which is the
    /// day after a day off. It is that day's own unlock clock, the time the
    /// person would usually start.
    ///
    /// Returns `nil` on a day off, when the previous night already unlocks on
    /// this day, and when the rule's unlock ends a lock on the same day.
    func morningAfterDayOff(on date: Date, calendar: Calendar = .current) -> Date? {
        let startOfDay = calendar.startOfDay(for: date)
        guard let window = configuredWindow(
            forDayContaining: startOfDay, extensionMinutes: 0, calendar: calendar
        ) else { return nil }
        if let previousDay = calendar.date(byAdding: .day, value: -1, to: startOfDay),
           let previous = configuredWindow(
               forDayContaining: previousDay, extensionMinutes: 0, calendar: calendar
           ), previous.unlockDate >= startOfDay {
            return nil
        }
        let minuteOfDay = ((rule(for: date, calendar: calendar).unlockMinutes % 1440) + 1440) % 1440
        guard let morning = configuredClock(
            minutes: minuteOfDay, on: startOfDay, calendar: calendar
        ), morning < window.lockDate else { return nil }
        return morning
    }
}
