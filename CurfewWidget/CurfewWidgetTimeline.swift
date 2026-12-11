import CurfewKit
import Foundation

/// The live enforcement state the app last wrote for the widget.
struct CurfewWidgetLiveState: Equatable {
    var phase: String
    var minutesRemaining: Int
    var lockDate: Date?
    var unlockDate: Date?
    var updatedAt: Date
}

/// What the widget shows from one moment on, free of WidgetKit.
struct CurfewWidgetMoment: Equatable {
    let date: Date
    /// `working`, `warning`, `locked` or `day_off`.
    let phase: String
    /// Whole minutes until curfew; never negative.
    let minutesRemaining: Int
    let lockDate: Date?
    let unlockDate: Date?
    /// Length of the waking day the sun is measured against.
    let dayMinutes: Int
}

/// The widget's timeline: the moments it shows and when it asks for more.
///
/// The deadline is resolved once, at `now`, and every moment up to the unlock
/// counts down to it, so an extension or override the app reported holds for
/// the whole timeline. Moments land on each minute the countdown changes for
/// the next hour, then every fifth minute up to curfew, so even a reload that
/// macOS defers leaves the widget at most five minutes behind.
struct CurfewWidgetTimeline {
    let moments: [CurfewWidgetMoment]
    let reloadDate: Date

    /// How long WidgetKit shows this timeline before asking for a new one.
    static let refreshInterval: TimeInterval = 60 * 60
    /// The app writes its live state only on phase and warning changes, so
    /// after this long the schedule is the better guess.
    static let liveStateLifetime: TimeInterval = 90 * 60

    private enum Deadline {
        case window(lock: Date, unlock: Date)
        case dayOff
    }

    init(
        now: Date,
        schedule: WeeklySchedule,
        warningIntervals: WarningIntervals = .default,
        live: CurfewWidgetLiveState?,
        calendar: Calendar = .current
    ) {
        let engine = CurfewEnforcementEngine(calendar: calendar)
        func evaluate(at date: Date) -> CurfewEvaluation {
            engine.evaluate(
                at: date,
                schedule: schedule,
                extensionMinutesGrantedToday: 0,
                overrideUntil: nil,
                warningIntervals: warningIntervals,
                workedMinutesToday: 0
            )
        }
        func dayMinutes(endingAt lock: Date) -> Int {
            Self.dayMinutes(endingAt: lock, schedule: schedule, calendar: calendar)
        }

        let deadline = Self.resolve(now: now, live: live, evaluation: evaluate(at: now))
        let warnsWithin = warningIntervals.normalized.thirtyMinutes

        func moment(at date: Date) -> CurfewWidgetMoment {
            if case .window(let lock, let unlock) = deadline, date < unlock {
                let minutes = Self.minutes(from: date, to: lock)
                return CurfewWidgetMoment(
                    date: date,
                    phase: minutes == 0 ? "locked" : minutes <= warnsWithin ? "warning" : "working",
                    minutesRemaining: minutes,
                    lockDate: lock,
                    unlockDate: unlock,
                    dayMinutes: dayMinutes(endingAt: lock)
                )
            }
            let eval = evaluate(at: date)
            return CurfewWidgetMoment(
                date: date,
                phase: Self.token(eval.phase),
                minutesRemaining: eval.phase == .dayOff ? 0 : max(0, eval.minutesRemaining),
                lockDate: eval.lockDate,
                unlockDate: eval.unlockDate,
                dayMinutes: eval.lockDate.map(dayMinutes(endingAt:)) ?? Self.fallbackDayMinutes
            )
        }

        self.moments = Self.entryDates(now: now, deadline: deadline, calendar: calendar)
            .map(moment(at:))
        self.reloadDate = now.addingTimeInterval(Self.refreshInterval)
    }

    /// The moment WidgetKit shows at `date`: the last one that has begun.
    func moment(at date: Date) -> CurfewWidgetMoment? {
        moments.last { $0.date <= date }
    }

    static func token(_ phase: EnforcementPhase) -> String {
        switch phase {
        case .working: "working"
        case .warning: "warning"
        case .locked: "locked"
        case .dayOff: "day_off"
        }
    }

    /// Whole minutes left, rounded up the way the app's engine rounds them,
    /// so "0:01" holds until the last second before curfew.
    static func minutes(from date: Date, to lock: Date) -> Int {
        let seconds = lock.timeIntervalSince(date)
        return seconds > 0 ? Int((seconds / 60).rounded(.up)) : 0
    }

    static let fallbackDayMinutes = CurfewWidgetPresentation.dayLengthMinutes

    /// Minutes from the unlock that began this waking day to `lock`. The
    /// previous night's window ends at that unlock; without one (the day
    /// before was off), the day starts at midnight.
    static func dayMinutes(
        endingAt lock: Date,
        schedule: WeeklySchedule,
        calendar: Calendar
    ) -> Int {
        let previous = schedule.scheduleWindow(
            for: lock.addingTimeInterval(-24 * 60 * 60), calendar: calendar
        )
        let start = previous.map(\.unlockDate).flatMap { $0 < lock ? $0 : nil }
            ?? calendar.startOfDay(for: lock)
        return max(1, Int(lock.timeIntervalSince(start) / 60))
    }

    /// Trusts the app's live state while it is fresh, since it carries
    /// extensions and overrides the schedule cannot know about.
    private static func resolve(
        now: Date,
        live: CurfewWidgetLiveState?,
        evaluation: CurfewEvaluation
    ) -> Deadline {
        let scheduled: Deadline = if evaluation.phase != .dayOff,
                                     let lock = evaluation.lockDate,
                                     let unlock = evaluation.unlockDate {
            .window(lock: lock, unlock: unlock)
        } else {
            .dayOff
        }
        guard let live, now.timeIntervalSince(live.updatedAt) < liveStateLifetime else {
            return scheduled
        }
        let unlock = live.unlockDate ?? evaluation.unlockDate
        switch live.phase {
        case "locked":
            guard let unlock, unlock > now else { return scheduled }
            return .window(lock: min(live.lockDate ?? now, now), unlock: unlock)
        case "working", "warning":
            // During an override the reported lock has already passed and the
            // countdown runs to the override's end instead.
            let lock = if let reported = live.lockDate, reported > now {
                reported
            } else {
                live.updatedAt.addingTimeInterval(TimeInterval(live.minutesRemaining * 60))
            }
            guard lock > now, let unlock, unlock > lock else { return scheduled }
            return .window(lock: lock, unlock: unlock)
        default:
            return scheduled
        }
    }

    private static func entryDates(now: Date, deadline: Deadline, calendar: Calendar) -> [Date] {
        var dates: Set<Date> = [now]
        let exactUntil = now.addingTimeInterval(refreshInterval)
        if case .window(let lock, let unlock) = deadline {
            var minutesBefore = 0
            var date = lock
            while date > now, minutesBefore <= 48 * 60 {
                if date <= exactUntil || minutesBefore % 5 == 0 {
                    dates.insert(date)
                }
                minutesBefore += 1
                date = lock.addingTimeInterval(-TimeInterval(minutesBefore * 60))
            }
            if unlock > now {
                dates.insert(unlock)
            }
        }
        if let midnight = calendar.date(
            byAdding: .day,
            value: 1,
            to: calendar.startOfDay(for: now)
        ) {
            dates.insert(midnight)
        }
        return dates.sorted()
    }
}
