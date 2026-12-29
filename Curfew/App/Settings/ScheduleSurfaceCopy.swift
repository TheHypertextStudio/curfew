import CurfewKit
import Foundation

/// Words for the schedule editor and the countdown, in the product's
/// vocabulary: "curfew" for when work ends, "unlocks" for the morning.
enum ScheduleSurfaceCopy {
    static let countdownPrefix = String(
        localized: "until curfew at",
        comment: "Countdown prefix preceding curfew time."
    )

    static let weeklyScheduleSubtitle = String(
        localized: "Pick when curfew starts and when this Mac unlocks.",
        comment: "Subtitle for the weekly schedule editor."
    )

    static let workEndsLabel = String(
        localized: "Curfew",
        comment: "Label for the curfew start time."
    )
    static let workResumesLabel = String(
        localized: "Unlocks",
        comment: "Label for the morning unlock time."
    )

    static let scheduleOffTitle = String(
        localized: "Schedule is off",
        comment: "Headline when weekly schedule is disabled."
    )
    static let turnOnSchedule = String(
        localized: "Turn on weekly schedule",
        comment: "Action enabling the weekly schedule."
    )
    static let pendingBeforeTurningOn = String(
        localized: "A change is waiting to apply. Turn the schedule on after it does.",
        comment: "Explanation shown when a pending change blocks arming the schedule."
    )

    static let immediateLockTitle = String(
        localized: "Curfew starts right away",
        comment: "Confirmation title when enabling schedule inside lock window."
    )
    static let immediateLockBody = String(
        localized: "Your schedule says work is already over, so this Mac locks as soon as you confirm.",
        comment: "Confirmation body explaining immediate lock."
    )
    static let immediateLockConfirm = String(
        localized: "Lock now",
        comment: "Confirmation button locking immediately."
    )
    static let immediateLockCancel = String(
        localized: "Not yet",
        comment: "Cancel button deferring immediate lock."
    )

    static func lockedUntil(_ unlock: String) -> String {
        String(
            localized: "This Mac is locked now. Unlocks at \(unlock).",
            comment: "Status sentence naming unlock time."
        )
    }
}
