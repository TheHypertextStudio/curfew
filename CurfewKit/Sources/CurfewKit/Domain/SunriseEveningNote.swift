import Foundation

/// Saved evening reflection note and optional mood/rating context carried
/// into Sunrise with its real timestamp so the morning view names the actual
/// day (`Yesterday · 6:02 PM` or `Friday · 6:02 PM`).
public struct SunriseEveningNote: Equatable, Sendable {
    public var text: String
    public var recordedAt: Date?
    public var ratingValue: Int?
    public var ratingScale: Int?
    public var mood: ReflectionMood?

    public init(
        text: String,
        recordedAt: Date? = nil,
        ratingValue: Int? = nil,
        ratingScale: Int? = nil,
        mood: ReflectionMood? = nil
    ) {
        self.text = text
        self.recordedAt = recordedAt
        self.ratingValue = ratingValue
        self.ratingScale = ratingScale
        self.mood = mood
    }

    /// Formats the real calendar day and time relative to `now`.
    public func dayLabel(
        relativeTo now: Date,
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        guard let recordedAt else { return "Evening note" }
        var localCalendar = calendar
        localCalendar.timeZone = timeZone
        let time = VoicePack.time(recordedAt, locale: locale, timeZone: timeZone)
        if localCalendar.isDate(recordedAt, inSameDayAs: now) {
            return "Earlier at \(time)"
        }
        if let yesterday = localCalendar.date(byAdding: .day, value: -1, to: now),
           localCalendar.isDate(recordedAt, inSameDayAs: yesterday) {
            return "Yesterday at \(time)"
        }
        var weekdayStyle = Date.FormatStyle().weekday(.wide)
        weekdayStyle.locale = locale
        weekdayStyle.timeZone = timeZone
        return "\(recordedAt.formatted(weekdayStyle)) at \(time)"
    }
}

/// The latest "What would you like to continue next time?" answer within ``maximumAge``.
public enum SunriseNote {
    /// How far back a note still greets the morning: Friday's note reaches
    /// Monday, last week's does not.
    public static let maximumAge: TimeInterval = 4 * 24 * 60 * 60

    public static func lastNight(in reflections: [Reflection], now: Date) -> String? {
        latest(in: reflections, now: now)?.text
    }

    /// Returns the newest non-empty evening note within ``maximumAge`` along
    /// with its timestamp and any rating or mood saved in the same reflection.
    public static func latest(in reflections: [Reflection], now: Date) -> SunriseEveningNote? {
        let candidates = reflections
            .filter {
                $0.gate == .evening && $0.timestamp <= now
                    && now.timeIntervalSince($0.timestamp) <= maximumAge
            }
            .sorted { $0.timestamp > $1.timestamp }
        for reflection in candidates {
            guard let answer = reflection.answers.first(where: {
                $0.promptID == ReflectionDefaults.leftForNextTimePromptID
            }), case .text(let text) = answer.value else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            var ratingValue: Int?
            var ratingScale: Int?
            var mood: ReflectionMood?
            for extra in reflection.answers {
                switch extra.value {
                case .rating(let value, let scale) where ratingValue == nil:
                    ratingValue = value
                    ratingScale = scale
                case .mood(let chosen) where mood == nil:
                    mood = chosen
                default:
                    break
                }
            }
            return SunriseEveningNote(
                text: trimmed,
                recordedAt: reflection.timestamp,
                ratingValue: ratingValue,
                ratingScale: ratingScale,
                mood: mood
            )
        }
        return nil
    }
}
