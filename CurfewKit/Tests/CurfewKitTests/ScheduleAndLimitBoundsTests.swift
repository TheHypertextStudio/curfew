@testable import CurfewKit
import Foundation
import Testing

/// The Settings window and `curfew-ctl` accept the same presets, work-hour
/// limits and weekly limit values, so both read them from CurfewKit.
struct ScheduleAndLimitBoundsTests {
    @Test("Each preset names the weekly schedule Settings applies")
    func presetSchedules() {
        #expect(SchedulePreset.nineToFive.schedule == .standardNineToFive)
        #expect(SchedulePreset.startupHours.schedule == .startupHours)
        #expect(SchedulePreset.halfDay.schedule == .halfDay)
    }

    @Test("Work-hour limits run from one to sixteen hours and default to eight")
    func workHourLimits() {
        #expect(DayRule.hoursLimitRange == 60 ... 960)
        #expect(DayRule.defaultHoursLimitMinutes == 480)
    }

    @Test("Weekly limits keep the ranges and steps Settings offers")
    func weeklyLimitBounds() {
        #expect(WeeklyLimit.extensionCount.allowedRange == 0 ... 10)
        #expect(WeeklyLimit.overrideCount.allowedRange == 0 ... 10)
        #expect(WeeklyLimit.extensionMinutes.allowedRange == 5 ... 60)
        #expect(WeeklyLimit.overrideMinutes.allowedRange == 15 ... 60)
        #expect(WeeklyLimit.extensionCount.step == 1)
        #expect(WeeklyLimit.extensionMinutes.step == 5)
        #expect(WeeklyLimit.overrideMinutes.accepts(20))
        #expect(!WeeklyLimit.overrideMinutes.accepts(22))
        #expect(!WeeklyLimit.overrideMinutes.accepts(10))
        #expect(!WeeklyLimit.extensionCount.accepts(11))
    }
}
