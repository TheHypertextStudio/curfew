import CurfewKit
import Foundation

/// Every line first-run setup shows, in one place, so the launch words
/// ("curfew", "this Mac", "the Curfew helper") stay consistent and testable.
enum GettingStartedCopy {
    /// Window title. Sentence case, like every other line in setup.
    static let windowTitle = String(localized: "Set up Curfew", comment: "Onboarding window title.")

    static let wordmark = String(localized: "Curfew", comment: "Product wordmark.")
    static let welcomeTitle = String(
        localized: "Curfew ends your work day.",
        comment: "Onboarding welcome headline."
    )
    static let welcomeLine = String(
        localized: "At the time you pick, this Mac locks until morning.",
        comment: "Onboarding welcome subtitle."
    )
    /// The three captions the welcome plays over one day, in order.
    static let introCaptions = [
        String(localized: "You work.", comment: "Onboarding intro caption 1."),
        String(localized: "At curfew, this Mac locks.", comment: "Onboarding intro caption 2."),
        String(localized: "In the morning it opens again.", comment: "Onboarding intro caption 3.")
    ]
    static let begin = String(localized: "Get started", comment: "Onboarding begin button.")
    static let skipIntro = String(localized: "Skip intro", comment: "Onboarding skip intro button.")
    static let watchAgain = String(localized: "Watch again", comment: "Onboarding replay button.")

    static let scheduleTitle = String(
        localized: "When should your day end?",
        comment: "Onboarding schedule step title."
    )
    static let curfewLabel = String(
        localized: "Curfew time",
        comment: "Onboarding curfew time label."
    )
    static let unlockLabel = String(
        localized: "Unlock time",
        comment: "Onboarding unlock time label."
    )
    static let daysLabel = String(
        localized: "Days that lock",
        comment: "Onboarding weekday picker label."
    )
    static let pickADay = String(
        localized: "Pick at least one day.",
        comment: "Onboarding validation message."
    )
    static let earlier = String(
        localized: "Earlier",
        comment: "Onboarding stepper decrement label."
    )
    static let later = String(localized: "Later", comment: "Onboarding stepper increment label.")
    static let useSchedule = String(
        localized: "Use this schedule",
        comment: "Onboarding confirm schedule button."
    )
    /// The small link that keeps the explicit "no automatic schedule" choice.
    static let noScheduleYet = String(
        localized: "No schedule yet",
        comment: "Onboarding skip schedule action."
    )
    static let noScheduleYetHint = String(
        localized: "Skips the schedule. Set a curfew any time in Schedule.",
        comment: "Hint under skip schedule action."
    )

    static let notificationsTitle = String(
        localized: "Notifications",
        comment: "Onboarding notifications title."
    )
    static let notificationsReason = String(
        localized: "So you hear about curfew 30, 15, 5 and 1 minute ahead.",
        comment: "Onboarding notifications rationale."
    )
    static let helperTitle = String(localized: "Curfew helper", comment: "Onboarding helper title.")
    static let helperReason = String(
        localized: "So this Mac stays locked if Curfew is quit.",
        comment: "Onboarding helper rationale."
    )
    static let accessibilityTitle = String(
        localized: "Accessibility",
        comment: "Onboarding accessibility title."
    )
    static let accessibilityReason = String(
        localized: "So shortcuts can't dismiss the lock.",
        comment: "Onboarding accessibility rationale."
    )
    /// The one line under the permission screen's heading.
    static let accessibilityLine = String(
        localized: "Allow Accessibility, so shortcuts can't dismiss the lock.",
        comment: "Onboarding accessibility instruction."
    )
    static let waitingForAccess = String(
        localized: "Waiting for System Settings",
        comment: "Onboarding permission waiting state."
    )
    static let allowed = String(
        localized: "Allowed",
        comment: "Onboarding permission granted state."
    )
    /// The two optional asks, as the rows that offer them.
    static let notificationsAsk = String(
        localized: "Warnings before curfew",
        comment: "Onboarding optional notifications row."
    )
    static let helperAsk = String(
        localized: "Stay locked if Curfew is quit",
        comment: "Onboarding optional helper row."
    )
    static let openSystemSettings = String(
        localized: "Open System Settings",
        comment: "Button opening System Settings."
    )
    static let dragInstruction = String(
        localized: "Drag Curfew into the list",
        comment: "Drag instruction for Accessibility."
    )

    /// Said once, plainly, when this build has a helper and it is not installed.
    static let helperAbsentNote = String(
        localized: "Without the Curfew helper, force quitting Curfew ends the lock early.",
        comment: "Note when helper is not installed."
    )

    static let previewLock = String(
        localized: "Preview the lock",
        comment: "Button previewing the lock screen."
    )
    static let endPreview = String(
        localized: "End preview",
        comment: "Button ending the lock screen preview."
    )

    static let signIn = String(localized: "Sign in", comment: "Onboarding sign in button.")

    static let accountTitle = String(
        localized: "Sign in to Curfew",
        comment: "Onboarding account step title."
    )
    static let accountLine = String(
        localized: "Your schedule and questions come with you.",
        comment: "Onboarding account subtitle."
    )
    /// The account offer: what signing in adds, then what staying local keeps.
    static let accountLines: [(symbol: String, text: String)] = [
        (
            "arrow.triangle.2.circlepath",
            String(
                localized: "Your schedule and questions on every device.",
                comment: "Onboarding account benefit 1."
            )
        ),
        (
            "iphone",
            String(
                localized: "Lock this Mac from your phone.",
                comment: "Onboarding account benefit 2."
            )
        ),
        (
            "lock.laptopcomputer",
            String(
                localized: "Or keep everything on this Mac.",
                comment: "Onboarding account local option."
            )
        )
    ]
    static let accountFailed = String(
        localized: "Sign in didn't finish. Try again, or use this Mac only.",
        comment: "Onboarding sign-in error."
    )
    static let accountSignedIn = String(
        localized: "Signed in. Your settings are on their way.",
        comment: "Onboarding sign-in success."
    )
    static let useLocally = String(
        localized: "Use on this Mac only",
        comment: "Onboarding local-only option."
    )
    static let useLocallyHint = String(
        localized: "Everything works on this Mac. Sync and phone controls need an account.",
        comment: "Onboarding local-only hint."
    )
    static let haveLicenseKey = String(
        localized: "I have a license key",
        comment: "Onboarding license key button."
    )
    static let licenseKeyPlaceholder = String(
        localized: "Paste your license key",
        comment: "Onboarding license key placeholder."
    )
    static let licenseActive = String(
        localized: "Curfew Plus is active",
        comment: "Onboarding license active state."
    )

    static let pitchTitle = String(
        localized: "What Curfew does",
        comment: "Onboarding pitch step title."
    )
    /// The pitch: three lines, each with its symbol.
    static let pitchLines: [(symbol: String, text: String)] = [
        (
            "moon.stars",
            String(localized: "Locks this Mac at bedtime.", comment: "Onboarding pitch line 1.")
        ),
        (
            "sunrise",
            String(
                localized: "Opens it in the morning with one question.",
                comment: "Onboarding pitch line 2."
            )
        ),
        (
            "square.stack.3d.up",
            String(
                localized: "Hides other apps while you work.",
                comment: "Onboarding pitch line 3."
            )
        )
    ]

    static let weeknightsLabel = String(localized: "Sunday to Thursday", comment: "Preset label.")
    static let weekendLabel = String(localized: "Friday and Saturday", comment: "Preset label.")
    static let weekdayMorningsLabel = String(
        localized: "Monday to Friday",
        comment: "Preset label."
    )
    static let weekendMorningsLabel = String(
        localized: "Saturday and Sunday",
        comment: "Preset label."
    )
}
