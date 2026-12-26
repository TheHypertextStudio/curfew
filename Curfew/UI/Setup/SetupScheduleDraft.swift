import CurfewKit
import Foundation

/// One night in setup's week. Both times are minutes on one line that starts
/// at the evening's midnight, so 10:00 PM is 1320 and 7:00 AM the next morning
/// is 1860, and the lock always comes before the unlock.
struct SetupNight: Equatable {
    var lock: Int
    var unlock: Int
    /// Whether this Mac locks that night at all.
    var locks = true
}

/// Setup's editable schedule: seven nights, and how they move together.
///
/// Every way of drawing the schedule question reads and changes only this, so
/// the picture can be replaced without touching setup or what gets saved.
struct SetupScheduleDraft: Equatable {
    /// The end of a night a person is moving.
    enum Edge {
        case lock
        case unlock
    }

    private(set) var nights: [Weekday: SetupNight]
    private(set) var pattern: SetupSchedulePattern
    /// The hours the week shows. Fixed when the draft is made, so nothing
    /// shifts under the pointer while a time is dragged.
    let axis: SetupWeekAxis

    init(nights: [Weekday: SetupNight], pattern: SetupSchedulePattern) {
        self.nights = nights
        self.pattern = pattern
        self.axis = SetupWeekAxis(showing: Array(nights.values))
    }

    /// Prefills from the current schedule, with the simplest pattern that
    /// describes it.
    static func prefilled(from schedule: WeeklySchedule) -> SetupScheduleDraft {
        let nights = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { day in
            (day, SetupNight(rule: schedule.rule(for: day)))
        })
        func share(_ days: [Weekday]) -> Bool {
            Set(days.map { [nights[$0]?.lock, nights[$0]?.unlock] }).count == 1
        }
        let pattern: SetupSchedulePattern = if !nights.values.allSatisfy(\.locks) {
            .eachNight
        } else if share(Weekday.allCases) {
            .everyNight
        } else if share(SetupWeekend.weeknights), share(SetupWeekend.nights) {
            .weekendsDiffer
        } else {
            .eachNight
        }
        return SetupScheduleDraft(nights: nights, pattern: pattern)
    }

    func night(_ day: Weekday) -> SetupNight {
        nights[day] ?? SetupNight(rule: .weekdayDefault)
    }

    /// The night the opening's Mac locks for: the first one that locks, so its
    /// times are the ones the schedule screen shows next.
    var openingNight: SetupNight {
        Weekday.allCases.map(night).first(where: \.locks) ?? SetupNight(
            lock: 22 * 60,
            unlock: 30 * 60
        )
    }

    /// Whether the draft can be used: at least one night locks.
    var hasNights: Bool {
        nights.values.contains(where: \.locks)
    }

    /// Switches how the nights relate. Weekend times start from the weeknight
    /// times, an hour later.
    func with(pattern: SetupSchedulePattern) -> SetupScheduleDraft {
        var next = self
        next.pattern = pattern
        guard pattern != .eachNight else { return next }
        let source = SetupWeekend.weeknights.map(night).first(where: \.locks)
            ?? night(.monday)
        for day in Weekday.allCases {
            next.nights[day] = SetupNight(lock: source.lock, unlock: source.unlock)
        }
        if pattern == .weekendsDiffer {
            next = next.moving(.unlock, of: .friday, by: 60).moving(.lock, of: .friday, by: 60)
        }
        return next
    }

    /// Moves one end of a night, and of every night that shares its times, to
    /// the nearest quarter hour that still leaves a sensible night.
    func moving(_ edge: Edge, of day: Weekday, to minute: Int) -> SetupScheduleDraft {
        var moved = night(day)
        let snapped = Int((Double(minute) / 15).rounded()) * 15
        switch edge {
        case .lock:
            let earliest = max(axis.range.lowerBound, moved.unlock - SetupNight.longest)
            let latest = min(
                max(SetupNight.latestLock, moved.lock),
                moved.unlock - SetupNight.shortest
            )
            moved.lock = min(max(snapped, earliest), max(earliest, latest))
        case .unlock:
            let earliest = max(
                min(SetupNight.latestLock, moved.unlock),
                moved.lock + SetupNight.shortest
            )
            let latest = min(axis.range.upperBound, moved.lock + SetupNight.longest)
            moved.unlock = max(min(snapped, latest), min(earliest, latest))
        }
        var next = self
        for other in pattern.nights(sharingWith: day) {
            next.nights[other]?.lock = moved.lock
            next.nights[other]?.unlock = moved.unlock
        }
        return next
    }

    func moving(_ edge: Edge, of day: Weekday, by minutes: Int) -> SetupScheduleDraft {
        let current = edge == .lock ? night(day).lock : night(day).unlock
        return moving(edge, of: day, to: current + minutes)
    }

    /// Turns one night on or off, which makes the nights independent.
    func toggling(_ day: Weekday) -> SetupScheduleDraft {
        var next = self
        next.pattern = .eachNight
        next.nights[day]?.locks.toggle()
        return next
    }

    /// The draft written over `base`: times and nights off for every day.
    func schedule(basedOn base: WeeklySchedule) -> WeeklySchedule {
        var next = base
        for (day, night) in nights {
            var rule = next.rule(for: day)
            rule.setClockTimes(
                lock: night.lock % SetupNight.day, unlock: night.unlock % SetupNight.day
            )
            rule.isDayOff = !night.locks
            next.rules[day] = rule
        }
        return next
    }
}

extension SetupNight {
    static let day = 1440
    /// The day in between is never longer than twenty hours or shorter than one.
    static let shortest = 4 * 60
    static let longest = 23 * 60
    /// 3:00 AM: a lock is never later, and an unlock never earlier, unless the
    /// saved schedule already was.
    static let latestLock = 27 * 60

    init(rule: DayRule) {
        // A curfew stored before that day's unlock is one after midnight.
        let lock = rule.lockMinutes < rule.unlockMinutes
            ? rule.lockMinutes + Self.day : rule.lockMinutes
        self.init(lock: lock, unlock: rule.unlockMinutes + Self.day, locks: !rule.isDayOff)
    }
}

/// The hours across setup's week: 6:00 PM to noon, wider when the saved
/// schedule reaches past either end.
struct SetupWeekAxis: Equatable {
    static let standard = SetupWeekAxis(range: 18 * 60 ... 36 * 60)
    private static let step = 3 * 60

    let range: ClosedRange<Int>

    private init(range: ClosedRange<Int>) {
        self.range = range
    }

    init(showing nights: [SetupNight]) {
        let usual = Self.standard.range
        let first = nights.map(\.lock).min() ?? usual.lowerBound
        let last = nights.map(\.unlock).max() ?? usual.upperBound
        self.range = min(usual.lowerBound, first / Self.step * Self.step)
            ... max(usual.upperBound, (last + Self.step - 1) / Self.step * Self.step)
    }

    /// The hours written under the week.
    var marks: [Int] {
        Array(stride(from: range.lowerBound, through: range.upperBound, by: Self.step))
    }

    /// Where a minute falls, from 0 at the left end to 1 at the right.
    func position(of minute: Int) -> Double {
        Double(minute - range.lowerBound) / Double(range.count - 1)
    }

    func minute(at position: Double) -> Int {
        range.lowerBound + Int((position * Double(range.count - 1)).rounded())
    }
}

/// One row of the week, with the times it writes out. A time shared with the
/// night above is written only there.
struct SetupWeekRow: Equatable, Identifiable {
    let day: Weekday
    let night: SetupNight
    let showsLock: Bool
    let showsUnlock: Bool

    var id: Weekday {
        day
    }

    static func rows(for draft: SetupScheduleDraft, firstWeekday: Int) -> [SetupWeekRow] {
        var above: SetupNight?
        return (0 ..< 7).compactMap { offset in
            guard let day = Weekday(rawValue: (firstWeekday - 1 + offset) % 7 + 1) else {
                return nil
            }
            let night = draft.night(day)
            let previous = above.flatMap { $0.locks ? $0 : nil }
            above = night
            return SetupWeekRow(
                day: day, night: night,
                showsLock: previous?.lock != night.lock,
                showsUnlock: previous?.unlock != night.unlock
            )
        }
    }
}
