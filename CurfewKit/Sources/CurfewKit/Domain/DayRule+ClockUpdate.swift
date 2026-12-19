public extension DayRule {
    /// Applies the fields carried by a queued clock edit to the rule at approval.
    /// Other settings may have changed while the request waited for consent.
    func applyingClockUpdate(
        lockMinutes: Int,
        unlockMinutes: Int? = nil,
        isDayOff: Bool? = nil
    ) -> DayRule {
        var updated = self
        updated.lockMinutes = lockMinutes
        if let unlockMinutes {
            updated.unlockMinutes = unlockMinutes
        }
        if let isDayOff {
            updated.isDayOff = isDayOff
        }
        return updated
    }
}

public extension DayRule {
    /// Minutes in one day; a stored lock at or past this is after midnight.
    static let minutesPerDay = 24 * 60

    /// Sets the curfew and morning unlock from clock times (minutes 0-1439).
    ///
    /// A curfew earlier on the clock than the unlock is after midnight. It ends
    /// that night, so it is stored a day on (``minutesPerDay`` or more). Storing
    /// it as minute 0 would mean the start of the same day: the Mac would lock
    /// all day, and a later curfew would compare as stricter than an earlier one.
    /// Setup, Settings and `curfew-ctl` all write clock times through here so a
    /// time means the same thing wherever it is chosen.
    ///
    /// - Parameters:
    ///   - lock: New curfew clock time, or `nil` to keep the current one.
    ///   - unlock: New unlock clock time, or `nil` to keep the current one.
    mutating func setClockTimes(lock: Int? = nil, unlock: Int? = nil) {
        let lockClock = lock ?? lockMinutes % Self.minutesPerDay
        let unlockClock = unlock ?? unlockMinutes
        unlockMinutes = unlockClock
        lockMinutes = lockClock < unlockClock ? lockClock + Self.minutesPerDay : lockClock
    }
}
