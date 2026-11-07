import Foundation

/// A recurring local-time window in a user-selected time zone.
public struct CommitmentSchedule: Codable, Equatable {
    public struct Occurrence: Equatable {
        public let startsAt: Date
        public let endsAt: Date
    }

    public enum ValidationError: Error {
        case invalidSchedule
    }

    public let weekdays: Set<Weekday>
    public let startMinute: Int
    public let endMinute: Int
    public let timeZoneIdentifier: String

    public init(
        weekdays: Set<Weekday>, startMinute: Int, endMinute: Int, timeZoneIdentifier: String
    ) throws {
        guard !weekdays.isEmpty, (0 ..< 1440).contains(startMinute),
              (0 ..< 1440).contains(endMinute), TimeZone(identifier: timeZoneIdentifier) != nil
        else { throw ValidationError.invalidSchedule }
        self.weekdays = weekdays
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    private enum CodingKeys: String, CodingKey {
        case weekdays, startMinute, endMinute, timeZoneIdentifier
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            weekdays: values.decode(Set<Weekday>.self, forKey: .weekdays),
            startMinute: values.decode(Int.self, forKey: .startMinute),
            endMinute: values.decode(Int.self, forKey: .endMinute),
            timeZoneIdentifier: values.decode(String.self, forKey: .timeZoneIdentifier)
        )
    }

    /// Resolve the active window, including one that started on the previous day.
    public func occurrence(containing date: Date) -> Occurrence? {
        guard let zone = TimeZone(identifier: timeZoneIdentifier) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: date)
        guard let previous = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }
        for day in [previous, today] {
            guard weekdays.contains(Weekday(from: day, calendar: calendar)),
                  let start = resolve(startMinute, on: day, calendar: calendar)
            else { continue }
            let endsNextDay = endMinute <= startMinute
            guard let endDay = calendar.date(byAdding: .day, value: endsNextDay ? 1 : 0, to: day),
                  let end = resolve(endMinute, on: endDay, calendar: calendar),
                  end > start, date >= start, date < end
            else { continue }
            return Occurrence(startsAt: start, endsAt: end)
        }
        return nil
    }

    private func resolve(_ minute: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(
            bySettingHour: minute / 60,
            minute: minute % 60,
            second: 0,
            of: day,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}
