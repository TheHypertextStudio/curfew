import CurfewKit
import Foundation
import Testing

struct ScheduleEditTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private static let engine = SchedulePolicyEngine(calendar: utc)
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func rule(lock: Int, unlock: Int, dayOff: Bool = false) -> DayRule {
        DayRule(isDayOff: dayOff, lockMinutes: lock, unlockMinutes: unlock)
    }

    private static var live: CurfewSettings {
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        settings
            .schedule =
            WeeklySchedule(rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
                (
                    $0,
                    rule(
                        lock: 22 * 60,
                        unlock: 5 * 60 + 30,
                        dayOff: $0 == .saturday || $0 == .sunday
                    )
                )
            }))
        return settings
    }

    @Test("A second edit stacks on the pending change instead of replacing it")
    func stacksOnPendingChange() {
        let first = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { $0.rules[.saturday] = Self.rule(lock: 22 * 60, unlock: 5 * 60 + 30) }
        let second = ScheduleEdit.propose(
            on: first, automaticScheduleEnabled: true, policy: Self.engine,
            now: Self.now.addingTimeInterval(60)
        ) { $0.rules[.sunday] = Self.rule(lock: 22 * 60, unlock: 5 * 60 + 30) }

        let proposed = second.pendingScheduleChange?.proposedSchedule
        #expect(proposed?.rule(for: .saturday).isDayOff == false)
        #expect(proposed?.rule(for: .sunday).isDayOff == false)
        #expect(second.schedule == Self.live.schedule)
        #expect(second.pendingScheduleChange?.classification == .stricter)
    }

    @Test("Loosening any day holds the whole edit for the 24-hour cooldown")
    func looseningWaitsTwentyFourHours() {
        let next = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { schedule in
            for day in Weekday.allCases {
                schedule.rules[day] = Self.rule(lock: 22 * 60, unlock: 5 * 60)
            }
        }
        #expect(next.schedule == Self.live.schedule)
        #expect(next.pendingScheduleChange?.classification == .weaker)
        #expect(next.pendingScheduleChange?.effectiveAt == Self.now.addingTimeInterval(86400))
    }

    @Test("A tightening edit on a pending loosening keeps the original cooldown")
    func tighteningKeepsCooldown() {
        let loosened = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { $0.rules[.monday] = Self.rule(lock: 22 * 60, unlock: 5 * 60) }
        let later = Self.now.addingTimeInterval(3600)
        let stacked = ScheduleEdit.propose(
            on: loosened, automaticScheduleEnabled: true, policy: Self.engine, now: later
        ) { $0.rules[.saturday] = Self.rule(lock: 22 * 60, unlock: 5 * 60 + 30) }

        #expect(stacked.pendingScheduleChange?.classification == .weaker)
        #expect(stacked.pendingScheduleChange?.effectiveAt == Self.now.addingTimeInterval(86400))
        #expect(stacked.pendingScheduleChange?.proposedSchedule.rule(for: .monday)
            .unlockMinutes == 300)
    }

    @Test("A further loosening restarts the cooldown")
    func furtherLooseningRestartsCooldown() {
        let loosened = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { $0.rules[.monday] = Self.rule(lock: 22 * 60, unlock: 5 * 60) }
        let later = Self.now.addingTimeInterval(3600)
        let stacked = ScheduleEdit.propose(
            on: loosened, automaticScheduleEnabled: true, policy: Self.engine, now: later
        ) { $0.rules[.tuesday] = Self.rule(lock: 23 * 60, unlock: 5 * 60 + 30) }

        #expect(stacked.pendingScheduleChange?.effectiveAt == later.addingTimeInterval(86400))
    }

    @Test("An edit back to the live schedule cancels the pending change")
    func revertCancelsPending() {
        let pending = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { $0.rules[.saturday] = Self.rule(lock: 22 * 60, unlock: 5 * 60 + 30) }
        let reverted = ScheduleEdit.propose(
            on: pending, automaticScheduleEnabled: true, policy: Self.engine, now: Self.now
        ) { $0.rules[.saturday] = Self.live.schedule.rule(for: .saturday) }
        #expect(reverted.pendingScheduleChange == nil)
        #expect(reverted.schedule == Self.live.schedule)
    }

    @Test("An inactive schedule saves the edit immediately")
    func inactiveScheduleAppliesNow() {
        let next = ScheduleEdit.propose(
            on: Self.live, automaticScheduleEnabled: false, policy: Self.engine, now: Self.now
        ) { $0.rules[.monday] = Self.rule(lock: 23 * 60, unlock: 5 * 60) }
        #expect(next.pendingScheduleChange == nil)
        #expect(next.schedule.rule(for: .monday).lockMinutes == 23 * 60)
    }
}
