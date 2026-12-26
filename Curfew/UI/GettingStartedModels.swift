import CurfewKit
import Foundation

/// Every line first-run setup shows, in one place, so the launch words
/// ("curfew", "this Mac", "the Curfew helper") stay consistent and testable.
enum GettingStartedCopy {
    /// Window title. Sentence case, like every other line in setup.
    static let windowTitle = String(localized: "Set up Curfew", comment: "Setup window title.")

    static let next = String(localized: "Continue", comment: "Setup button that moves on.")
    static let done = String(localized: "Done", comment: "Setup button that closes a review.")

    // MARK: The opening

    static let openingTitle = String(
        localized: "Curfew ends your work day.",
        comment: "Setup opening headline."
    )
    static let skip = String(
        localized: "Skip",
        comment: "Button that ends the setup opening animation."
    )
    static let signIn = String(localized: "Sign in", comment: "Setup sign in button.")
    /// What an account adds, as the button's tooltip.
    static let accountLine = String(
        localized: "Use one schedule on your Macs and phone, and lock this Mac from your phone.",
        comment: "Tooltip for what an account adds."
    )
    static let accountFailed = String(
        localized: "Sign in didn't finish. Try again, or choose This Mac only.",
        comment: "Setup sign in failure."
    )
    static let accountSignedIn = String(
        localized: "Signed in. Your settings are on their way.",
        comment: "Setup signed in state."
    )
    static let useLocally = String(
        localized: "This Mac only",
        comment: "Setup button that skips the account."
    )
    static let useLocallyHint = String(
        localized: "Everything works on this Mac. Sync and phone controls need an account.",
        comment: "Hint for the button that skips the account."
    )
    static let haveLicenseKey = String(
        localized: "Enter license key",
        comment: "Setup button that shows the license key field."
    )
    static let licenseKeyPlaceholder = String(
        localized: "Paste your license key",
        comment: "License key field placeholder."
    )
    static let licenseActive = String(
        localized: "Curfew Plus is active",
        comment: "Setup license active state."
    )

    // MARK: The week

    static let nightsLabel = String(
        localized: "Nights",
        comment: "Label for the choice of which nights share their times."
    )
    static let useSchedule = String(
        localized: "Use this schedule",
        comment: "Setup schedule confirm button."
    )
    /// The button that keeps the explicit "no automatic schedule" choice.
    static let noScheduleYet = String(
        localized: "No schedule yet",
        comment: "Setup button that skips the schedule."
    )
    static let noScheduleYetHint = String(
        localized: "Skips the schedule. Set a curfew any time in Schedule.",
        comment: "Hint for the button that skips the schedule."
    )

    // MARK: The questions

    static let atCurfew = String(
        localized: "At curfew",
        comment: "Label for the questions asked at curfew."
    )
    static let inTheMorning = String(
        localized: "In the morning",
        comment: "Label for the questions asked in the morning."
    )

    // MARK: Permission, warnings and restarts

    /// The one line on the permission screen.
    static let accessibilityLine = String(
        localized: "Allow Accessibility so shortcuts can't dismiss the lock.",
        comment: "Setup Accessibility reason."
    )
    static let waitingForAccess = String(
        localized: "Waiting for System Settings",
        comment: "Setup state while System Settings is open."
    )
    static let allowed = String(localized: "Allowed", comment: "Setup permission granted state.")
    static let openSystemSettings = String(
        localized: "Open System Settings",
        comment: "Setup button that opens System Settings."
    )
    static let openSystemSettingsHint = String(
        localized: "Opens Accessibility with Curfew ready to drag into the list.",
        comment: "Hint for the button that opens System Settings."
    )
    static let dragInstruction = String(
        localized: "Drag Curfew into the list",
        comment: "Instruction on the floating panel with the Curfew icon."
    )

    static let notificationsAsk = String(
        localized: "Notifications",
        comment: "Setup notifications row."
    )
    static let notificationsReason = String(
        localized: "Shows each warning while you work in another app.",
        comment: "Setup notifications tooltip."
    )

    static let helperAsk = String(
        localized: "Lock again if Curfew is quit",
        comment: "Setup Curfew helper row."
    )
    static let installHelper = String(
        localized: "Install helper",
        comment: "Setup button that installs the Curfew helper."
    )
    static let helperReason = String(
        localized: "Installs the Curfew helper, which locks this Mac again if Curfew is quit.",
        comment: "Setup Curfew helper tooltip."
    )
    static let openAtLogin = String(
        localized: "Open Curfew at login",
        comment: "Setup open at login switch."
    )
    static let menuBarIcon = String(
        localized: "Show time left in the menu bar",
        comment: "Setup menu bar icon switch."
    )

    /// Said once, plainly, when this build has a helper and it is not installed.
    static let helperAbsentNote = String(
        localized: "Without the Curfew helper, force quitting Curfew ends the lock early.",
        comment: "Setup note when the Curfew helper is not installed."
    )

    // MARK: Work blocks

    static let docketAsk = String(
        localized: "When a Docket task starts",
        comment: "Setup Docket work block row."
    )
    static let calendarAsk = String(
        localized: "When a calendar event starts",
        comment: "Setup calendar work block row."
    )
    static let connect = String(localized: "Connect", comment: "Setup button that connects Docket.")
    static let chooseCalendar = String(
        localized: "Choose calendar",
        comment: "Setup button that picks a calendar."
    )

    // MARK: The last screen

    static let previewLockHint = String(
        localized: "Shows the lock for a few seconds. Nothing locks.",
        comment: "Hint for the button that previews the lock."
    )
    static let previewLock = String(
        localized: "Preview the lock",
        comment: "Setup button that previews the lock."
    )
    static let endPreview = String(
        localized: "End preview",
        comment: "Button that ends the lock preview."
    )
    static let openCurfew = String(localized: "Open Curfew", comment: "Setup finish button.")
    static let back = String(localized: "Back", comment: "Setup back button.")

    static let immediateLockTitle = String(
        localized: "This Mac locks right away",
        comment: "Setup immediate lock confirmation title."
    )
    static let immediateLockMessage = String(
        localized: "It's already curfew, so finishing setup locks this Mac now.",
        comment: "Setup immediate lock confirmation message."
    )
    static let immediateLockConfirm = String(
        localized: "Finish and lock",
        comment: "Setup immediate lock confirm button."
    )
    static let immediateLockCancel = String(
        localized: "Change the times",
        comment: "Setup immediate lock cancel button."
    )

    /// The last screen's statement of when this Mac next locks. Times come
    /// from the locale formatter; never a hard-coded 24-hour string.
    static func readyLine(curfew: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let curfew else {
            return String(
                localized: "No curfew is set.",
                comment: "Ready line when no curfew is scheduled."
            )
        }
        let time = curfew.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(curfew, inSameDayAs: now) {
            let hour = calendar.component(.hour, from: curfew)
            return hour >= 17
                ? String(
                    localized: "This Mac locks tonight at \(time).",
                    comment: "Ready line for tonight's curfew."
                )
                : String(
                    localized: "This Mac locks today at \(time).",
                    comment: "Ready line for a curfew before the evening."
                )
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(curfew, inSameDayAs: tomorrow) {
            return String(
                localized: "This Mac locks tomorrow at \(time).",
                comment: "Ready line for tomorrow's curfew."
            )
        }
        let weekday = curfew.formatted(.dateTime.weekday(.wide))
        return String(
            localized: "This Mac locks \(weekday) at \(time).",
            comment: "Ready line for a later curfew: weekday, then time."
        )
    }

    static func unlockLine(_ unlock: Date) -> String {
        let time = unlock.formatted(date: .omitted, time: .shortened)
        return String(
            localized: "It unlocks at \(time).",
            comment: "Ready line for the unlock time."
        )
    }
}

/// One screen of first-run setup.
///
/// Persisted progress keys off `rawValue`, so a value saved on some Macs never
/// moves or gets reused. Screens that are gone keep their old value in
/// ``retired``, and ``order`` says where each screen sits.
enum FirstRunStep: Int, CaseIterable, Identifiable {
    /// The opening: sign in, use this Mac alone, or enter a license key.
    case account = 6
    /// The week: when this Mac locks and unlocks.
    case schedule = 0
    /// The questions at curfew and in the morning.
    case reflection = 8
    /// Accessibility, the one required grant.
    case permissions = 1
    /// When the warnings before curfew start, and notifications.
    case warnings = 10
    /// The Curfew helper, open at login and the menu bar.
    case background = 12
    /// Optional tools that start work blocks, such as Docket.
    case integrations = 11
    /// Setup is committed; states the next curfew, then opens Curfew.
    case ready = 2

    /// The screens in the order a person meets them.
    static let order = allCases

    /// Screens that come after setup is committed (enforcement armed). A
    /// person who quits on one of these comes back to it.
    static let afterCommit: Set<FirstRunStep> = [.warnings, .background, .integrations, .ready]

    /// The screen that took over from each one earlier versions had: the
    /// closing offer, the welcome, the optional asks, the pitch, the morning.
    private static let retired: [Int: FirstRunStep] = [
        3: .ready, 4: .schedule, 5: .background, 7: .schedule, 9: .reflection
    ]

    /// The screen saved progress resumes on, whichever version saved it.
    static func saved(_ rawValue: Int) -> FirstRunStep? {
        FirstRunStep(rawValue: rawValue) ?? retired[rawValue]
    }

    var id: Int {
        rawValue
    }

    /// Where the screen sits in ``order``.
    var position: Int {
        Self.order.firstIndex(of: self) ?? 0
    }

    var title: String {
        switch self {
        case .account: GettingStartedCopy.openingTitle
        case .schedule: String(
                localized: "When should this Mac be locked?",
                comment: "Setup schedule screen title."
            )
        case .reflection: String(
                localized: "What should Curfew ask you?",
                comment: "Setup reflection screen title."
            )
        case .permissions: String(
                localized: "Let Curfew lock this Mac.",
                comment: "Setup permissions screen title."
            )
        case .warnings: String(
                localized: "When should warnings start?",
                comment: "Setup warnings screen title."
            )
        case .background: String(
                localized: "Stay locked after a restart.",
                comment: "Setup background screen title."
            )
        case .integrations: String(
                localized: "Start work blocks from your tools.",
                comment: "Setup integrations screen title."
            )
        case .ready: String(localized: "This Mac is ready.", comment: "Setup ready screen title.")
        }
    }
}
