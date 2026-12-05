@testable import CurfewKit
import Foundation
import Testing

struct WallClockJumpTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(
        wall: TimeInterval, elapsed: TimeInterval, boot: String = "boot-a"
    ) -> WallClockReading {
        WallClockReading(
            bootSession: boot, wallTime: start.addingTimeInterval(wall), elapsedSeconds: elapsed
        )
    }

    @Test("Time passing normally, asleep or awake, is not a jump")
    func ordinaryTimeIsNotAJump() {
        let earlier = reading(wall: 0, elapsed: 100)
        #expect(reading(wall: 1, elapsed: 101).wallClockOffset(since: earlier) == nil)
        #expect(reading(wall: 28800, elapsed: 28900).wallClockOffset(since: earlier) == nil)
        #expect(reading(wall: 30, elapsed: 101).wallClockOffset(since: earlier) == nil)
    }

    @Test("A clock set forward or back reports how far it moved")
    func movedClockReportsTheOffset() {
        let earlier = reading(wall: 0, elapsed: 100)
        #expect(reading(wall: 86401, elapsed: 101).wallClockOffset(since: earlier) == 86400)
        #expect(reading(wall: -3599, elapsed: 101).wallClockOffset(since: earlier) == -3600)
    }

    @Test("Readings from another boot cannot be compared")
    func anotherBootIsNotCompared() {
        let earlier = reading(wall: 0, elapsed: 100, boot: "boot-a")
        #expect(reading(wall: 86400, elapsed: 5, boot: "boot-b")
            .wallClockOffset(since: earlier) == nil)
    }

    @Test("Shifting keeps every waiting change the same real time away")
    func shiftingMovesEveryPendingChange() {
        var settings = CurfewSettings.default
        settings.pendingScheduleChange = PendingScheduleChange(
            proposedSchedule: settings.schedule, requestedAt: start,
            effectiveAt: start.addingTimeInterval(86400), classification: .weaker
        )
        settings.pendingLimitChanges = [PendingLimitChange(
            limit: .overrideCount, value: 5, requestedAt: start,
            effectiveAt: start.addingTimeInterval(86400)
        )]

        let shifted = settings.shiftingPendingChanges(by: 172_800)

        #expect(shifted.pendingScheduleChange?.effectiveAt == start.addingTimeInterval(259_200))
        #expect(shifted.pendingScheduleChange?.requestedAt == start.addingTimeInterval(172_800))
        #expect(shifted.pendingLimitChanges.first?.effectiveAt == start.addingTimeInterval(259_200))
        #expect(shifted.schedule == settings.schedule)
    }
}
