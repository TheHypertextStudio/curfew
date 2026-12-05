import Foundation

/// The wall clock paired with time elapsed since boot, taken at one moment.
///
/// Elapsed time keeps counting through sleep and ignores changes to the
/// system clock, so comparing two readings from the same boot shows how far
/// someone moved the wall clock between them.
public struct WallClockReading: Codable, Equatable, Sendable {
    /// Identifies the boot. Elapsed time restarts at every boot, so readings
    /// from different boots cannot be compared.
    public var bootSession: String

    /// The wall clock at the reading.
    public var wallTime: Date

    /// Seconds since boot, including sleep.
    public var elapsedSeconds: TimeInterval

    public init(bootSession: String, wallTime: Date, elapsedSeconds: TimeInterval) {
        self.bootSession = bootSession
        self.wallTime = wallTime
        self.elapsedSeconds = elapsedSeconds
    }

    /// How far the wall clock moved between `earlier` and this reading beyond
    /// the time that passed, or `nil` when it stayed within `tolerance` or the
    /// readings come from different boots.
    public func wallClockOffset(
        since earlier: WallClockReading,
        tolerance: TimeInterval = WallClockReading.tolerance
    ) -> TimeInterval? {
        guard earlier.bootSession == bootSession else { return nil }
        let offset = wallTime.timeIntervalSince(earlier.wallTime) -
            (elapsedSeconds - earlier.elapsedSeconds)
        return abs(offset) > tolerance ? offset : nil
    }

    /// Network time corrections move the clock by seconds. A minute is far
    /// above that and far below any change that could shorten a wait.
    public static let tolerance: TimeInterval = 60
}

public extension CurfewSettings {
    /// Moves every waiting schedule and limit change by `offset`, so a wall
    /// clock moved by `offset` leaves each change the same real time to wait.
    func shiftingPendingChanges(by offset: TimeInterval) -> CurfewSettings {
        var next = self
        if var pending = next.pendingScheduleChange {
            pending.requestedAt.addTimeInterval(offset)
            pending.effectiveAt.addTimeInterval(offset)
            next.pendingScheduleChange = pending
        }
        next.pendingLimitChanges = next.pendingLimitChanges.map { change in
            var change = change
            change.requestedAt.addTimeInterval(offset)
            change.effectiveAt.addTimeInterval(offset)
            return change
        }
        return next
    }
}
