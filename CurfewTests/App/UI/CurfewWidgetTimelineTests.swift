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

    @Test("A timeline built at unlock still counts down that afternoon")
    func morningTimelineStaysCurrent() throws {
        let built = timeline(at(5, 0))
        let shown = try #require(built.moment(at: at(14, 43)))
        #expect(shown.phase == "working")
        #expect((437 ... 442).contains(shown.minutesRemaining), "showed \(shown.minutesRemaining)")
        #expect(built.reloadDate <= at(6, 0))
    }

    @Test("Every minute of the next hour shows the exact time left")
    func exactForTheNextHour() throws {
        let now = at(14, 43, 20)
        let built = timeline(now)
        for offset in stride(from: 0, to: 3600, by: 15) {
            let date = now.addingTimeInterval(TimeInterval(offset))
            let shown = try #require(built.moment(at: date))
            #expect(
                shown.minutesRemaining == ceilMinutes(from: date, to: at(22, 0)),
                "at +\(offset)s"
            )
        }
        #expect(built.reloadDate <= now.addingTimeInterval(3600))
    }

    @Test("Up to curfew no entry is more than five minutes stale")
    func neverFrozenBeforeCurfew() throws {
        let now = at(5, 0)
        let built = timeline(now)
        for offset in stride(from: 0, to: 17 * 3600, by: 60) {
            let date = now.addingTimeInterval(TimeInterval(offset))
            let shown = try #require(built.moment(at: date))
            let exact = ceilMinutes(from: date, to: at(22, 0))
            #expect(shown.minutesRemaining - exact <= 5, "at \(date)")
            #expect(shown.minutesRemaining >= exact, "at \(date)")
        }
    }

    @Test("The final minutes count down and curfew names the unlock")
    func finalMinutesThenCurfew() throws {
        let built = timeline(at(21, 57, 30))
        #expect(try #require(built.moment(at: at(21, 58, 59))).minutesRemaining == 2)
        #expect(try #require(built.moment(at: at(21, 59, 59))).minutesRemaining == 1)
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
        #expect(built.reloadDate <= at(15, 43))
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

    @Test("A live state from hours ago gives way to the schedule")
    func staleLiveStateIgnored() throws {
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 1020,
            lockDate: at(23, 0), unlockDate: at(5, 0, day: 12), updatedAt: at(5, 0)
        )
        let shown = try #require(timeline(at(14, 43), live: live).moment(at: at(14, 43)))
        #expect(shown.minutesRemaining == 437)
        #expect(shown.lockDate == at(22, 0))
    }

    @Test("An override counts down to its own end")
    func overrideCountsToItsEnd() throws {
        let live = CurfewWidgetLiveState(
            phase: "working", minutesRemaining: 20,
            lockDate: at(22, 0), unlockDate: at(5, 0, day: 12), updatedAt: at(22, 30)
        )
        let built = timeline(at(22, 31), live: live)
        let now = try #require(built.moment(at: at(22, 31)))
        #expect(now.phase == "warning")
        #expect(now.minutesRemaining == 19)
        #expect(now.lockDate == at(22, 50))
        #expect(try #require(built.moment(at: at(22, 50))).phase == "locked")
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
