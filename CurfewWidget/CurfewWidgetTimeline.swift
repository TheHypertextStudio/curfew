import CurfewKit
import Foundation

/// The live enforcement state the app last wrote for the widget.
struct CurfewWidgetLiveState: Equatable {
    var phase: String
    var minutesRemaining: Int
    var lockDate: Date?
    var unlockDate: Date?
    var updatedAt: Date
    /// When the countdown reaches zero: the curfew, or the end of an override
    /// that locks the Mac again tonight. Apps before 0.0.27 did not write it.
    var deadline: Date?
    /// End of an override or release that keeps the Mac unlocked past curfew
    /// without re-locking tonight.
    var overrideUntil: Date?
    /// True when an hours-based countdown is paused while the user is idle.
    var isCountdownPaused: Bool

    init(
        phase: String,
        minutesRemaining: Int,
        lockDate: Date?,
        unlockDate: Date?,
        updatedAt: Date,
        deadline: Date? = nil,
        overrideUntil: Date? = nil,
        isCountdownPaused: Bool = false
    ) {
        self.phase = phase
        self.minutesRemaining = minutesRemaining
        self.lockDate = lockDate
        self.unlockDate = unlockDate
        self.updatedAt = updatedAt
        self.deadline = deadline
        self.overrideUntil = overrideUntil
        self.isCountdownPaused = isCountdownPaused
    }
}

/// What the widget shows from one moment on, free of WidgetKit.
struct CurfewWidgetMoment: Equatable {
    let date: Date
    /// `working`, `warning`, `locked`, `released` or `day_off`.
    let phase: String
    /// Whole minutes until curfew; never negative.
    let minutesRemaining: Int
    let lockDate: Date?
    let unlockDate: Date?
    /// Length of the waking day the sun is measured against.
    let dayMinutes: Int
    /// Active countdown interval rendered natively by WidgetKit when the
    /// countdown is running.
    let countdownRange: Range<Date>?
    /// True when an hours-based countdown is paused while the user is idle.
    let isCountdownPaused: Bool

    init(
        date: Date,
        phase: String,
        minutesRemaining: Int,
        lockDate: Date?,
        unlockDate: Date?,
        dayMinutes: Int,
        countdownRange: Range<Date>? = nil,
        isCountdownPaused: Bool = false
    ) {
        self.date = date
        self.phase = phase
        self.minutesRemaining = minutesRemaining
        self.lockDate = lockDate
        self.unlockDate = unlockDate
        self.dayMinutes = dayMinutes
        self.countdownRange = countdownRange
        self.isCountdownPaused = isCountdownPaused
    }
}

/// What the widget shows at any moment, worked out from the app's live state
/// and the schedule in force.
///
/// The app's live state wins until the window it describes ends, because it
/// carries extensions, overrides and Call it a day, which the schedule cannot
/// know about. The app rewrites it on every change, so its age says nothing
/// about whether it still holds.
struct CurfewWidgetForecast {
    private enum Window {
        case countdown(deadline: Date, unlock: Date)
        case paused(minutesRemaining: Int, deadline: Date, unlock: Date)
        case released(until: Date)
        case dayOff
    }

    private enum LiveWindow {
        case countdown(deadline: Date, unlock: Date)
        case paused(minutesRemaining: Int, deadline: Date, unlock: Date)
        case released(until: Date)

        var end: Date {
            switch self {
            case .countdown(_, let unlock): unlock
            case .paused(_, _, let unlock): unlock
            case .released(let until): until
            }
        }
    }

    private let schedule: WeeklySchedule
    private let warnsWithin: Int
    private let warningIntervals: WarningIntervals
    private let calendar: Calendar
    private let live: LiveWindow?

    init(
        now: Date,
        schedule: WeeklySchedule,
        warningIntervals: WarningIntervals = .default,
        live: CurfewWidgetLiveState?,
        calendar: Calendar = .current
    ) {
        self.schedule = schedule
        self.warningIntervals = warningIntervals
        self.warnsWithin = warningIntervals.normalized.thirtyMinutes
        self.calendar = calendar
        let scheduledUnlock = Self.evaluate(
            at: now, schedule: schedule, warningIntervals: warningIntervals, calendar: calendar
        ).unlockDate
        self.live = live.flatMap {
            Self.resolve($0, now: now, scheduledUnlock: scheduledUnlock)
        }
    }

    /// What the widget shows at `date`.
    func moment(at date: Date) -> CurfewWidgetMoment {
        switch window(at: date) {
        case .countdown(let deadline, let unlock) where date < deadline:
            let minutes = Self.minutes(from: date, to: deadline)
            return CurfewWidgetMoment(
                date: date,
                phase: minutes <= warnsWithin ? "warning" : "working",
                minutesRemaining: minutes,
                lockDate: deadline,
                unlockDate: unlock,
                dayMinutes: dayMinutes(endingAt: deadline),
                countdownRange: date ..< deadline
            )
        case .countdown(let deadline, let unlock):
            return Self.staticMoment(
                date: date, phase: "locked", lockDate: deadline,
                unlockDate: unlock, dayMinutes: dayMinutes(endingAt: deadline)
            )
        case .paused(let minutes, let deadline, let unlock):
            return Self.staticMoment(
                date: date,
                phase: minutes <= warnsWithin ? "warning" : "working",
                minutesRemaining: max(0, minutes),
                lockDate: deadline,
                unlockDate: unlock,
                dayMinutes: dayMinutes(endingAt: deadline),
                isCountdownPaused: true
            )
        case .released(let until):
            return Self.staticMoment(date: date, phase: "released", unlockDate: until)
        case .dayOff:
            return Self.staticMoment(date: date, phase: "day_off")
        }
    }

    private static func staticMoment(
        date: Date,
        phase: String,
        minutesRemaining: Int = 0,
        lockDate: Date? = nil,
        unlockDate: Date? = nil,
        dayMinutes: Int = fallbackDayMinutes,
        isCountdownPaused: Bool = false
    ) -> CurfewWidgetMoment {
        CurfewWidgetMoment(
            date: date, phase: phase, minutesRemaining: minutesRemaining,
            lockDate: lockDate, unlockDate: unlockDate, dayMinutes: dayMinutes,
            countdownRange: nil, isCountdownPaused: isCountdownPaused
        )
    }

    /// The next coarse timeline entry after `date`: every 15 minutes during
    /// working hours, every 5 minutes inside the warning window, and always on
    /// exact warning, lock, unlock, release-end, and day-off midnight edges.
    /// Live countdown text handles second-level and minute-level progression
    /// between entries without archiving 1,400+ snapshots per reload.
    func nextTimelineDate(after date: Date) -> Date {
        let next: Date? = switch window(at: date) {
        case .countdown(let deadline, _) where date < deadline:
            nextCountdownStep(after: date, deadline: deadline)
        case .countdown(_, let unlock):
            unlock
        case .paused(_, _, let unlock):
            unlock
        case .released(let until):
            until
        case .dayOff:
            calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        }
        guard let next, next > date else { return date.addingTimeInterval(60) }
        return next
    }

    private func nextCountdownStep(after date: Date, deadline: Date) -> Date {
        let warningStart = deadline.addingTimeInterval(-TimeInterval(warnsWithin * 60))
        if date < warningStart {
            let step = Self.alignedStep(after: date, interval: 15 * 60)
            return min(step, warningStart)
        }
        let step = Self.alignedStep(after: date, interval: 5 * 60)
        return min(step, deadline)
    }

    private static func alignedStep(after date: Date, interval: TimeInterval) -> Date {
        let seconds = date.timeIntervalSinceReferenceDate
        let nextTick = (floor(seconds / interval) + 1) * interval
        return Date(timeIntervalSinceReferenceDate: nextTick)
    }

    /// The first moment after `date` at which the widget shows something
    /// different: the next whole minute of the countdown, the curfew, the
    /// unlock, the end of a release, or midnight on a day off.
    func nextChange(after date: Date) -> Date {
        let next: Date? = switch window(at: date) {
        case .countdown(let deadline, _) where date < deadline:
            // The countdown rounds up, so it drops a minute each time the
            // time left reaches a whole number of minutes.
            deadline.addingTimeInterval(
                -TimeInterval((Self.minutes(from: date, to: deadline) - 1) * 60)
            )
        case .countdown(_, let unlock):
            unlock
        case .paused(_, _, let unlock):
            unlock
        case .released(let until):
            until
        case .dayOff:
            calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
        }
        guard let next, next > date else { return date.addingTimeInterval(60) }
        return next
    }

    private func window(at date: Date) -> Window {
        if let live, date < live.end {
            return switch live {
            case .countdown(let deadline, let unlock):
                .countdown(deadline: deadline, unlock: unlock)
            case .paused(let minutes, let deadline, let unlock):
                .paused(minutesRemaining: minutes, deadline: deadline, unlock: unlock)
            case .released(let until):
                .released(until: until)
            }
        }
        let evaluation = Self.evaluate(
            at: date, schedule: schedule, warningIntervals: warningIntervals, calendar: calendar
        )
        guard evaluation.phase != .dayOff,
              let lock = evaluation.lockDate,
              let unlock = evaluation.unlockDate else { return .dayOff }
        return .countdown(deadline: lock, unlock: unlock)
    }

    private static func evaluate(
        at date: Date,
        schedule: WeeklySchedule,
        warningIntervals: WarningIntervals,
        calendar: Calendar
    ) -> CurfewEvaluation {
        CurfewEnforcementEngine(calendar: calendar).evaluate(
            at: date,
            schedule: schedule,
            extensionMinutesGrantedToday: 0,
            overrideUntil: nil,
            warningIntervals: warningIntervals,
            workedMinutesToday: 0
        )
    }

    /// The window the app's live state describes, while it lasts.
    private static func resolve(
        _ live: CurfewWidgetLiveState,
        now: Date,
        scheduledUnlock: Date?
    ) -> LiveWindow? {
        if live.phase == "working" || live.phase == "warning",
           let overrideUntil = live.overrideUntil,
           overrideUntil > now {
            return .released(until: overrideUntil)
        }
        guard let unlock = live.unlockDate ?? scheduledUnlock,
              unlock > now else { return nil }
        switch live.phase {
        case "locked":
            return .countdown(deadline: min(live.lockDate ?? now, now), unlock: unlock)
        case "working", "warning":
            // Apps before 0.0.27 did not write the deadline. During an
            // override their reported lock has already passed, and the
            // countdown runs to the override's end instead.
            let deadline = live.deadline ?? live.lockDate.flatMap { $0 > now ? $0 : nil }
                ?? (live.minutesRemaining > 0
                    ? live.updatedAt.addingTimeInterval(TimeInterval(live.minutesRemaining * 60))
                    : nil)
            if live.isCountdownPaused {
                let deadline = live.deadline ?? live.lockDate ?? now
                return .paused(
                    minutesRemaining: live.minutesRemaining,
                    deadline: deadline,
                    unlock: unlock
                )
            }
            if let deadline, deadline > now, deadline < unlock {
                return .countdown(deadline: deadline, unlock: unlock)
            }
            if live.overrideUntil == nil,
               let lockDate = live.lockDate,
               lockDate <= now,
               live.updatedAt >= lockDate {
                return .released(until: unlock)
            }
            return nil
        default:
            return nil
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
    private func dayMinutes(endingAt lock: Date) -> Int {
        let previous = schedule.scheduleWindow(
            for: lock.addingTimeInterval(-24 * 60 * 60), calendar: calendar
        )
        let start = previous.map(\.unlockDate).flatMap { $0 < lock ? $0 : nil }
            ?? calendar.startOfDay(for: lock)
        return max(1, Int(lock.timeIntervalSince(start) / 60))
    }
}

/// The widget's timeline: one moment for every change the face shows over
/// the next day, so it stays exact to the minute however long macOS waits to
/// reload it.
///
/// The app reloads the timeline whenever anything it was built from changes,
/// so the reload WidgetKit schedules only ever extends the horizon.
struct CurfewWidgetTimeline {
    let moments: [CurfewWidgetMoment]
    let reloadDate: Date

    /// How far ahead the timeline is exact without a reload.
    static let horizon: TimeInterval = 24 * 60 * 60
    /// When WidgetKit should ask for the next timeline: early enough that a
    /// reload macOS defers by many hours still lands inside the horizon.
    static let refreshInterval: TimeInterval = 6 * 60 * 60

    init(
        now: Date,
        schedule: WeeklySchedule,
        warningIntervals: WarningIntervals = .default,
        live: CurfewWidgetLiveState?,
        calendar: Calendar = .current
    ) {
        let forecast = CurfewWidgetForecast(
            now: now,
            schedule: schedule,
            warningIntervals: warningIntervals,
            live: live,
            calendar: calendar
        )
        let end = now.addingTimeInterval(Self.horizon)
        var moments: [CurfewWidgetMoment] = []
        var date = now
        while date <= end {
            moments.append(forecast.moment(at: date))
            date = forecast.nextTimelineDate(after: date)
        }
        self.moments = moments
        self.reloadDate = now.addingTimeInterval(Self.refreshInterval)
    }

    /// The moment WidgetKit shows at `date`: the last one that has begun.
    func moment(at date: Date) -> CurfewWidgetMoment? {
        moments.last { $0.date <= date }
    }
}
