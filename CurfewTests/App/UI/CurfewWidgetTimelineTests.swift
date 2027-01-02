import CurfewKit
import Foundation
import Testing

/// Pins the widget's timeline to a 10 PM curfew and a 5 AM unlock in Los
/// Angeles, the schedule the 0.0.25 widget showed "15:00" for at 2:43 PM.
struct CurfewWidgetTimelineTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar
    }()

    private static func rule(off: Bool = false) -> DayRule {
        DayRule(isDayOff: off, lockMinutes: 22 * 60, unlockMinutes: 5 * 60)
    }

    private let nightly = WeeklySchedule(
        rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, rule()) })
    )

    /// December 11, 2026 is a Friday.
    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0, day: Int = 11) -> Date {
        Self.calendar.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second
        )) ?? .distantPast
    }

    private func timeline(
        _ now: Date,
        schedule: WeeklySchedule? = nil,
        live: CurfewWidgetLiveState? = nil
    ) -> CurfewWidgetTimeline {
        CurfewWidgetTimeline(
            now: now, schedule: schedule ?? nightly, live: live, calendar: Self.calendar
        )
    }

    private func ceilMinutes(from date: Date, to deadline: Date) -> Int {
        Int((deadline.timeIntervalSince(date) / 60).rounded(.up))
    }

    /// What the widget would draw for the moment shown at `date`.
    private func presentation(_ built: CurfewWidgetTimeline, at date: Date) throws
        -> CurfewWidgetPresentation {
        let shown = try #require(built.moment(at: date))
        return CurfewWidgetPresentation(
            phase: shown.phase, minutesRemaining: shown.minutesRemaining,
            lockDate: shown.lockDate, unlockDate: shown.unlockDate,
            dayMinutes: shown.dayMinutes
        )
    }

    @Test("At 7 AM with curfew at 10 PM, the afternoon fallback entry points at 10 PM")
    func morningTimelineIsExactThatAfternoon() throws {
        let built = timeline(at(7, 0))
        let shown = try #require(built.moment(at: at(14, 43)))
        #expect(shown.countdownRange == nil)
        #expect(shown.date <= at(14, 43))
        #expect(shown.lockDate == at(22, 0))
        let forecast = CurfewWidgetForecast(
            now: at(7, 0), schedule: nightly, live: nil, calendar: Self.calendar
        )
        let exact = forecast.moment(at: at(14, 43))
        #expect(exact.minutesRemaining == 437)
        let afternoon = CurfewWidgetPresentation(
            phase: exact.phase, minutesRemaining: exact.minutesRemaining,
            lockDate: exact.lockDate, unlockDate: exact.unlockDate,
            dayMinutes: exact.dayMinutes
        )
        #expect(afternoon.headline == "7:17")
    }

    @Test("Every moment from morning to curfew forecasts the exact time left and sun")
    func exactAllDay() throws {
        let now = at(7, 0, 20)
        let forecast = CurfewWidgetForecast(
            now: now, schedule: nightly, live: nil, calendar: Self.calendar
        )
        for offset in stride(from: 0, to: 15 * 3600 - 20, by: 20) {
            let date = now.addingTimeInterval(TimeInterval(offset))
            let shown = forecast.moment(at: date)
            let exact = ceilMinutes(from: date, to: at(22, 0))
            #expect(shown.minutesRemaining == exact, "at +\(offset)s")
            let presentation = CurfewWidgetPresentation(
                phase: shown.phase, minutesRemaining: shown.minutesRemaining,
                lockDate: shown.lockDate, unlockDate: shown.unlockDate,
                dayMinutes: shown.dayMinutes
            )
            let sun = try #require(presentation.sunHeight)
            #expect(abs(sun - Double(exact) / Double(17 * 60)) < 0.000_1, "at +\(offset)s")
        }
    }

    @Test("A timeline stays minute-exact for 3 hours and valid for 24 hours without reload")
    func exactForTheNextDayWithoutReload() throws {
        let now = at(14, 43, 20)
        let built = timeline(now)
        #expect(built.reloadDate == now.addingTimeInterval(2 * 3600))
        for offset in stride(from: 0, to: 3 * 3600, by: 30) {
            let date = now.addingTimeInterval(TimeInterval(offset))
            let shown = try #require(built.moment(at: date))
            let exact = ceilMinutes(from: date, to: at(22, 0))
            #expect(shown.minutesRemaining == exact, "at +\(offset)s")
            #expect(shown.countdownRange == nil, "at +\(offset)s")
        }
        for offset in stride(from: 0, to: 24 * 3600, by: 30) {
            let date = now.addingTimeInterval(TimeInterval(offset))
            let shown = try #require(built.moment(at: date))
            let today = at(22, 0)
            let morning = at(5, 0, day: 12)
            #expect(shown.countdownRange == nil, "at +\(offset)s")
            if date < today {
                #expect(shown.lockDate == today, "at +\(offset)s")
            } else if date < morning {
                #expect(shown.phase == "locked", "at +\(offset)s")
                #expect(shown.unlockDate == morning)
            } else {
                #expect(shown.phase == "working", "at +\(offset)s")
                #expect(shown.lockDate == at(22, 0, day: 12))
            }
        }
    }

    @Test("Entries keep 1-minute steps for 3 hours then coarse steps to phase boundaries")
    func entriesAreLeanAndHitPhaseBoundaries() throws {
        let now = at(7, 0)
        let built = timeline(now)
        let dates = built.moments.map(\.date)
        #expect(dates == dates.sorted())
        #expect(Set(dates).count == dates.count)
        // 3h of 1-minute entries plus coarse fallback entries stays well under 320.
        #expect(built.moments.count <= 320)
        #expect(dates.contains(at(7, 1)))
        #expect(dates.contains(at(9, 59)))
        #expect(dates.contains(at(21, 30)))
        #expect(dates.contains(at(22, 0)))
        #expect(dates.contains(at(5, 0, day: 12)))
        let afternoon = try #require(built.moment(at: at(14, 43)))
        #expect(afternoon.countdownRange == nil)
        #expect(afternoon.lockDate == at(22, 0))
    }

    @Test("The final minutes count down minute by minute and curfew names the unlock")
    func finalMinutesThenCurfew() throws {
        let now = at(21, 57, 30)
        let built = timeline(now)
        let forecast = CurfewWidgetForecast(
            now: now, schedule: nightly, live: nil, calendar: Self.calendar
        )
        #expect(forecast.moment(at: at(21, 58, 59)).minutesRemaining == 2)
        #expect(forecast.moment(at: at(21, 59, 59)).minutesRemaining == 1)
        let beforeLock = try #require(built.moment(at: at(21, 59, 59)))
        #expect(beforeLock.minutesRemaining == 1)
        #expect(beforeLock.lockDate == at(22, 0))
        #expect(beforeLock.countdownRange == nil)
        let curfew = try #require(built.moment(at: at(22, 0)))
        #expect(curfew.phase == "locked")
        #expect(curfew.unlockDate == at(5, 0, day: 12))
    }

    @Test("After curfew the widget waits for morning, then counts to the next curfew")
    func overnightThenMorning() throws {
        let built = timeline(at(23, 10))
        let night = try #require(built.moment(at: at(23, 10)))
        #expect(night.phase == "locked")
        #expect(night.unlockDate == at(5, 0, day: 12))
        let morning = try #require(built.moment(at: at(5, 0, day: 12)))
        #expect(morning.phase == "working")
        #expect(morning.minutesRemaining == 17 * 60)
        #expect(morning.lockDate == at(22, 0, day: 12))
    }

    @Test("A day off switches to the next day's curfew at midnight")
    func dayOffUntilMidnight() throws {
        var schedule = nightly
        schedule.rules[.friday] = Self.rule(off: true)
        let built = timeline(at(14, 0), schedule: schedule)
        #expect(try #require(built.moment(at: at(23, 59))).phase == "day_off")
        let saturday = try #require(built.moment(at: at(0, 0, day: 12)))
        #expect(saturday.phase == "working")
        #expect(saturday.lockDate == at(22, 0, day: 12))
    }

    @Test("With no schedule every moment is a day off")
    func noSchedule() {
        let built = timeline(at(14, 43), schedule: .allDaysOff)
        #expect(built.moments.allSatisfy { $0.phase == "day_off" })
        #expect(built.moments.count <= 3)
    }

    @Test("A fresh extension holds for the whole timeline, not just the first entry")
    func extensionHolds() throws {
        let live = CurfewWidgetLiveState(
            phase: "warning", minutesRemaining: 35,
            lockDate: at(22, 15), unlockDate: at(5, 0, day: 12), updatedAt: at(21, 40)
        )
        let built = timeline(at(21, 41), live: live)
        let later = try #require(built.moment(at: at(22, 5)))
        #expect(later.phase != "locked")
        #expect(later.minutesRemaining == 10)
        #expect(later.lockDate == at(22, 15))
        #expect(try #require(built.moment(at: at(22, 15))).phase == "locked")
    }

    @Test("A live state holds for as long as its window lasts, however old it is")
    func oldLiveStateStillHolds() throws {
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 1080,
            lockDate: at(23, 0), unlockDate: at(5, 0, day: 12), updatedAt: at(5, 0)
        )
        let built = timeline(at(14, 43), live: live)
        let shown = try #require(built.moment(at: at(14, 43)))
        #expect(shown.minutesRemaining == 497)
        #expect(shown.lockDate == at(23, 0))
        #expect(try #require(built.moment(at: at(22, 30))).phase != "locked")
        #expect(try #require(built.moment(at: at(23, 0))).phase == "locked")
    }

    @Test("A live state from a window that has ended gives way to the schedule")
    func endedLiveStateIgnored() throws {
        let live = CurfewWidgetLiveState(
            phase: "locked", minutesRemaining: 0,
            lockDate: at(22, 0, day: 10), unlockDate: at(5, 0), updatedAt: at(22, 0, day: 10)
        )
        let shown = try #require(timeline(at(14, 43), live: live).moment(at: at(14, 43)))
        #expect(shown.phase == "working")
        #expect(shown.minutesRemaining == 437)
        #expect(shown.lockDate == at(22, 0))
    }

    @Test("An override counts down to the second it ends")
    func overrideCountsToItsEnd() throws {
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 30,
            lockDate: at(22, 0), unlockDate: at(5, 0, day: 12), updatedAt: at(22, 20, 40),
            deadline: at(22, 50, 20)
        )
        let built = timeline(at(22, 21), live: live)
        let forecast = CurfewWidgetForecast(
            now: at(22, 21), schedule: nightly, live: live, calendar: Self.calendar
        )
        let now = try #require(built.moment(at: at(22, 21)))
        #expect(now.phase == "warning")
        #expect(now.minutesRemaining == 30)
        #expect(now.lockDate == at(22, 50, 20))
        #expect(now.countdownRange == nil)
        #expect(forecast.moment(at: at(22, 49, 30)).minutesRemaining == 1)
        #expect(forecast.moment(at: at(22, 50, 10)).minutesRemaining == 1)
        let beforeLock = try #require(built.moment(at: at(22, 50, 10)))
        #expect(beforeLock.minutesRemaining == 1)
        #expect(beforeLock.lockDate == at(22, 50, 20))
        #expect(try #require(built.moment(at: at(22, 50, 20))).phase == "locked")
    }

    @Test("The sun is measured against the whole waking day")
    func sunMeasuresTheWakingDay() throws {
        let shown = try #require(timeline(at(14, 43)).moment(at: at(14, 43)))
        #expect(shown.dayMinutes == 17 * 60)
        let presentation = CurfewWidgetPresentation(
            phase: shown.phase, minutesRemaining: shown.minutesRemaining,
            lockDate: shown.lockDate, unlockDate: shown.unlockDate,
            dayMinutes: shown.dayMinutes
        )
        let height = try #require(presentation.sunHeight)
        #expect(abs(height - 437.0 / 1020.0) < 0.001)
    }
}

/// Covers override releases past unlock and hours-mode idle pause behavior.
struct CurfewWidgetOverrideTimelineTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar
    }()

    private let nightly = WeeklySchedule(
        rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
            ($0, DayRule(isDayOff: false, lockMinutes: 22 * 60, unlockMinutes: 5 * 60))
        })
    )

    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0, day: Int = 11) -> Date {
        Self.calendar.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second
        )) ?? .distantPast
    }

    private func timeline(_ now: Date, live: CurfewWidgetLiveState) -> CurfewWidgetTimeline {
        CurfewWidgetTimeline(now: now, schedule: nightly, live: live, calendar: Self.calendar)
    }

    @Test("An override extending past scheduled unlock keeps the widget unlocked until it ends")
    func overridePastUnlockShowsReleased() throws {
        let releaseEnd = at(7, 30, day: 12)
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 0,
            lockDate: at(22, 0), unlockDate: at(5, 0, day: 12), updatedAt: at(22, 15),
            deadline: nil, overrideUntil: releaseEnd
        )
        let built = timeline(at(22, 20), live: live)
        let duringNight = try #require(built.moment(at: at(23, 0)))
        #expect(duringNight.phase == "released")
        #expect(duringNight.unlockDate == releaseEnd)

        let pastScheduledUnlock = try #require(built.moment(at: at(6, 0, day: 12)))
        #expect(pastScheduledUnlock.phase == "released")
        #expect(pastScheduledUnlock.unlockDate == releaseEnd)

        let afterRelease = try #require(built.moment(at: at(7, 30, day: 12)))
        #expect(afterRelease.phase == "working")
        #expect(afterRelease.lockDate == at(22, 0, day: 12))
    }

    @Test("A morning or break-glass release equal to unlock stays unlocked through the night")
    func releaseUntilScheduledUnlockShowsReleased() throws {
        let unlock = at(5, 0, day: 12)
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 0,
            lockDate: at(22, 0), unlockDate: unlock, updatedAt: at(22, 10),
            deadline: nil, overrideUntil: unlock
        )
        let built = timeline(at(22, 15), live: live)
        let night = try #require(built.moment(at: at(23, 30)))
        #expect(night.phase == "released")
        #expect(night.unlockDate == unlock)

        let morning = try #require(built.moment(at: unlock))
        #expect(morning.phase == "working")
        #expect(morning.lockDate == at(22, 0, day: 12))
    }

    @Test("A legacy working snapshot after curfew with no deadline stays unlocked until unlock")
    func legacyWorkingAfterCurfewStaysReleased() throws {
        let unlock = at(5, 0, day: 12)
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 0,
            lockDate: at(22, 0), unlockDate: unlock, updatedAt: at(22, 5),
            deadline: nil
        )
        let built = timeline(at(22, 15), live: live)
        let night = try #require(built.moment(at: at(23, 0)))
        #expect(night.phase == "released")
        #expect(night.unlockDate == unlock)
    }

    @Test("A paused hours-mode snapshot holds remaining minutes with a lean timeline")
    func pausedSnapshotHoldsMinutesWithoutLiveTimer() throws {
        let unlock = at(5, 0, day: 12)
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 120,
            lockDate: at(16, 0), unlockDate: unlock, updatedAt: at(14, 0),
            deadline: at(16, 0), isCountdownPaused: true
        )
        let built = timeline(at(14, 5), live: live)
        let paused = try #require(built.moment(at: at(14, 25)))
        #expect(paused.phase == "working")
        #expect(paused.minutesRemaining == 120)
        #expect(paused.isCountdownPaused == true)
        #expect(paused.countdownRange == nil)
        #expect(built.moments.filter { $0.date < unlock }.count == 1)

        let morning = try #require(built.moment(at: unlock))
        #expect(morning.isCountdownPaused == false)
        #expect(morning.countdownRange == nil)
    }
}
