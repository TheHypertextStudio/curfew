@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Every night at 10:00 PM to 7:00 AM.
private let everyNight = SetupScheduleDraft(
    nights: Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
        ($0, SetupNight(lock: 22 * 60, unlock: 31 * 60))
    }),
    pattern: .everyNight
)

struct SetupSchedulePatternTests {
    @Test("Every night locks all seven nights at one time")
    func everyNightLocks() {
        let schedule = everyNight.toggling(.sunday).with(pattern: .everyNight)
            .schedule(basedOn: .standardNineToFive)
        for day in Weekday.allCases {
            #expect(!schedule.rule(for: day).isDayOff)
            #expect(schedule.rule(for: day).lockMinutes == 22 * 60)
            #expect(schedule.rule(for: day).unlockMinutes == 7 * 60)
        }
    }

    @Test("Later on weekends gives Friday and Saturday nights their own times, an hour later")
    func weekends() {
        var draft = everyNight.with(pattern: .weekendsDiffer)
        #expect(draft.night(.friday) == SetupNight(lock: 23 * 60, unlock: 32 * 60))
        draft = draft.moving(.lock, of: .saturday, to: 23 * 60 + 30)
        let schedule = draft.schedule(basedOn: .standardNineToFive)
        #expect(schedule.rule(for: .friday).lockMinutes == 23 * 60 + 30)
        #expect(schedule.rule(for: .saturday).unlockMinutes == 8 * 60)
        #expect(schedule.rule(for: .sunday).lockMinutes == 22 * 60)
        #expect(schedule.rule(for: .thursday).unlockMinutes == 7 * 60)
    }

    @Test("The opening shows the times a new person's schedule starts from")
    func openingNight() {
        let fresh = SetupScheduleDraft.prefilled(from: CurfewSettings.default.schedule)
        #expect(fresh.openingNight == SetupNight(lock: 22 * 60, unlock: 30 * 60))
        #expect(fresh.night(.monday) == fresh.openingNight)
        let saved = SetupScheduleDraft.prefilled(from: .standardNineToFive)
        #expect(saved.openingNight == SetupNight(lock: 18 * 60, unlock: 32 * 60))
        #expect(SetupScheduleDraft.prefilled(from: .allDaysOff).openingNight == fresh.openingNight)
    }

    @Test("Moving one night moves the nights that share its time")
    func groupsMoveTogether() {
        let all = everyNight.moving(.lock, of: .tuesday, to: 21 * 60)
        #expect(Weekday.allCases.allSatisfy { all.night($0).lock == 21 * 60 })
        let weekdays = everyNight.with(pattern: .weekendsDiffer)
            .moving(.unlock, of: .sunday, to: 30 * 60)
        #expect(weekdays.night(.thursday).unlock == 30 * 60)
        #expect(weekdays.night(.friday).unlock == 32 * 60)
        let one = everyNight.with(pattern: .eachNight).moving(.lock, of: .tuesday, to: 21 * 60)
        #expect(one.night(.tuesday).lock == 21 * 60)
        #expect(one.night(.wednesday).lock == 22 * 60)
    }

    @Test("Turning a night off makes it a day off, and at least one night must lock")
    func nightsOff() {
        var draft = everyNight.toggling(.friday)
        #expect(draft.pattern == .eachNight)
        #expect(draft.schedule(basedOn: .standardNineToFive).rule(for: .friday).isDayOff)
        #expect(!draft.schedule(basedOn: .standardNineToFive).rule(for: .monday).isDayOff)
        for day in Weekday.allCases where day != .friday {
            #expect(draft.hasNights)
            draft = draft.toggling(day)
        }
        #expect(!draft.hasNights)
        #expect(draft.with(pattern: .everyNight).hasNights)
    }

    @Test("A schedule reads back as the pattern it was made with")
    func prefill() {
        let base = WeeklySchedule.standardNineToFive
        #expect(SetupScheduleDraft
            .prefilled(from: everyNight.schedule(basedOn: base)) == everyNight)
        let weekend = everyNight.with(pattern: .weekendsDiffer)
        #expect(SetupScheduleDraft.prefilled(from: weekend.schedule(basedOn: base)) == weekend)
        let picked = everyNight.toggling(.monday)
        #expect(SetupScheduleDraft.prefilled(from: picked.schedule(basedOn: base)) == picked)
        let uneven = everyNight.with(pattern: .eachNight).moving(.lock, of: .monday, to: 20 * 60)
        #expect(SetupScheduleDraft.prefilled(from: uneven.schedule(basedOn: base)) == uneven)
    }

    @Test("A curfew at or after midnight ends that night, not the start of the same day")
    func midnightCurfewEndsTheNight() throws {
        let draft = everyNight.with(pattern: .weekendsDiffer).moving(
            .lock,
            of: .friday,
            to: 24 * 60
        )
        let schedule = draft.schedule(basedOn: .standardNineToFive)
        #expect(schedule.rule(for: .friday).lockMinutes == 24 * 60)
        #expect(schedule.rule(for: .sunday).lockMinutes == 22 * 60)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // Friday 18 December 2026, 8:14 PM: still four hours before curfew.
        let fridayEvening = try #require(calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: 20, minute: 14)
        ))
        let window = try #require(schedule.scheduleWindow(for: fridayEvening, calendar: calendar))
        #expect(window.lockDate > fridayEvening)
        #expect(calendar.component(.day, from: window.lockDate) == 19)
        let next = try #require(
            CurfewAppModel.nextCurfew(in: schedule, after: fridayEvening, calendar: calendar)
        )
        #expect(next.lock == window.lockDate)
        #expect(SetupScheduleDraft.prefilled(from: schedule).night(.friday).lock == 24 * 60)
    }
}

struct SetupScheduleMoveTests {
    @Test("A time lands on the nearest quarter hour")
    func snaps() {
        #expect(everyNight.moving(.lock, of: .monday, to: 21 * 60 + 8).night(.monday).lock
            == 21 * 60 + 15)
        #expect(everyNight.moving(.unlock, of: .monday, by: -15).night(.monday).unlock
            == 30 * 60 + 45)
    }

    @Test("The lock stays between 6:00 PM and 3:00 AM, and the unlock between 3:00 AM and noon")
    func stopsAtTheEnds() {
        #expect(everyNight.moving(.lock, of: .monday, to: 0).night(.monday).lock == 18 * 60)
        #expect(everyNight.moving(.lock, of: .monday, to: 5000).night(.monday).lock == 27 * 60)
        #expect(everyNight.moving(.unlock, of: .monday, to: 5000).night(.monday).unlock == 36 * 60)
        #expect(everyNight.moving(.unlock, of: .monday, to: 0).night(.monday).unlock == 27 * 60)
    }

    @Test("A night is never shorter than four hours")
    func shortestNight() {
        let early = everyNight.moving(.unlock, of: .monday, to: 28 * 60)
        #expect(early.moving(.lock, of: .monday, to: 27 * 60).night(.monday).lock == 24 * 60)
        let late = everyNight.moving(.lock, of: .monday, to: 27 * 60)
        #expect(late.moving(.unlock, of: .monday, to: 27 * 60).night(.monday).unlock == 31 * 60)
    }

    @Test("A saved schedule outside the usual hours keeps its times and widens the week")
    func unusualSchedule() {
        let rules = Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
            ($0, DayRule(isDayOff: false, lockMinutes: 14 * 60 + 10, unlockMinutes: 9 * 60))
        })
        let draft = SetupScheduleDraft.prefilled(from: WeeklySchedule(rules: rules))
        #expect(draft.night(.monday).lock == 14 * 60 + 10)
        #expect(draft.axis.range == 12 * 60 ... 36 * 60)
        #expect(draft
            .schedule(basedOn: WeeklySchedule(rules: rules)) == WeeklySchedule(rules: rules))
        // Moving it in does not shrink the week under the pointer.
        let moved = draft.moving(.lock, of: .monday, to: 20 * 60)
        #expect(moved.night(.monday).lock == 20 * 60)
        #expect(moved.axis == draft.axis)
    }
}

struct SetupWeekTests {
    private let axis = SetupWeekAxis.standard

    @Test("The week runs from 6:00 PM to noon, marked every three hours")
    func marks() {
        #expect(axis.range == 18 * 60 ... 36 * 60)
        #expect(axis.marks == [18, 21, 24, 27, 30, 33, 36].map { $0 * 60 })
        #expect(axis.position(of: 18 * 60) == 0)
        #expect(axis.position(of: 27 * 60) == 0.5)
        #expect(axis.minute(at: 0.5) == 27 * 60)
        #expect(axis.minute(at: axis.position(of: 1321)) == 1321)
    }

    @Test("A time is written once, on the first night that has it")
    func labelsWhereTheyChange() {
        let rows = SetupWeekRow.rows(
            for: everyNight.with(pattern: .weekendsDiffer),
            firstWeekday: 1
        )
        #expect(rows.map(\.day) == [
            .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday
        ])
        #expect(rows.map(\.showsLock) == [true, false, false, false, false, true, false])
        #expect(rows.map(\.showsUnlock) == [true, false, false, false, false, true, false])
    }

    @Test("A night after a night off writes its times again")
    func labelsAfterANightOff() {
        let rows = SetupWeekRow.rows(for: everyNight.toggling(.wednesday), firstWeekday: 2)
        #expect(rows.first?.day == .monday)
        #expect(rows.map(\.showsLock) == [true, false, false, true, false, false, false])
    }
}
