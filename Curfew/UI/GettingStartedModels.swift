import CurfewKit
import Foundation

/// Every line first-run setup shows, in one place, so the launch words
/// ("curfew", "this Mac", "the Curfew helper") stay consistent and testable.
enum GettingStartedCopy {
    /// Window title. Sentence case, like every other line in setup.
    static let windowTitle = "Set up Curfew"

    // MARK: The opening

    static let openingTitle = "Curfew ends your work day."
    static let skip = "Skip"
    static let signIn = "Sign in"
    /// What an account adds, as the button's tooltip.
    static let accountLine = "Use one schedule on every Mac, and lock this one from your phone."
    static let accountFailed = "Sign in didn't finish. Try again, or use this Mac only."
    static let accountSignedIn = "Signed in. Your settings are on their way."
    static let useLocally = "Use on this Mac only"
    static let useLocallyHint = "Everything works on this Mac. Sync and phone controls need an account."
    static let haveLicenseKey = "I have a license key"
    static let licenseKeyPlaceholder = "Paste your license key"
    static let licenseActive = "Curfew Plus is active"

    // MARK: The week

    static let nightsLabel = "Nights"
    static let useSchedule = "Use this schedule"
    /// The button that keeps the explicit "no automatic schedule" choice.
    static let noScheduleYet = "No schedule yet"
    static let noScheduleYetHint = "Skips the schedule. Set a curfew any time in Schedule."

    // MARK: The questions

    static let atCurfew = "At curfew"
    static let inTheMorning = "In the morning"

    // MARK: Permission, warnings and restarts

    /// The one line on the permission screen.
    static let accessibilityLine = "Allow Accessibility so shortcuts can't dismiss the lock."
    static let waitingForAccess = "Waiting for System Settings"
    static let allowed = "Allowed"
    static let openSystemSettings = "Open System Settings"
    static let dragInstruction = "Drag Curfew into the list"

    static let notificationsAsk = "Notifications"
    static let notificationsReason = "Shows each warning while you work in another app."

    static let helperAsk = "Lock again if Curfew is quit"
    static let installHelper = "Install helper"
    static let helperReason = "Installs the Curfew helper, which locks this Mac again if Curfew is quit."
    static let openAtLogin = "Open Curfew at login"
    static let menuBarIcon = "Show time left in the menu bar"

    /// Said once, plainly, when this build has a helper and it is not installed.
    static let helperAbsentNote =
        "Without the Curfew helper, force quitting Curfew ends the lock early."

    // MARK: Work blocks

    static let docketAsk = "When a Docket task starts"
    static let calendarAsk = "When a calendar event starts"
    static let connect = "Connect"
    static let chooseCalendar = "Choose calendar"

    // MARK: The last screen

    static let previewLock = "Preview the lock"
    static let endPreview = "End preview"
    static let openCurfew = "Open Curfew"
    static let back = "Back"

    static let immediateLockTitle = "This Mac locks right away"
    static let immediateLockMessage =
        "It's already curfew, so finishing setup locks this Mac now."
    static let immediateLockConfirm = "Finish and lock"
    static let immediateLockCancel = "Change the times"

    /// The last screen's statement of when this Mac next locks. Times come
    /// from the locale formatter; never a hard-coded 24-hour string.
    static func readyLine(curfew: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let curfew else {
            return "No curfew is set."
        }
        let time = curfew.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(curfew, inSameDayAs: now) {
            let hour = calendar.component(.hour, from: curfew)
            return hour >= 17
                ? "This Mac locks tonight at \(time)." : "This Mac locks today at \(time)."
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(curfew, inSameDayAs: tomorrow) {
            return "This Mac locks tomorrow at \(time)."
        }
        return "This Mac locks \(curfew.formatted(.dateTime.weekday(.wide))) at \(time)."
    }

    static func unlockLine(_ unlock: Date) -> String {
        "It unlocks at \(unlock.formatted(date: .omitted, time: .shortened))."
    }
}

/// One screen of first-run setup.
///
/// Persisted progress keys off `rawValue`, so a value saved on some Macs never
/// moves or gets reused. Screens that are gone keep their old value in
/// ``retired``, and ``order`` says where each screen sits.
enum FirstRunStep: Int, CaseIterable, Identifiable {
    /// The opening: sign in, use this Mac only, or enter a license key.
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
        case .schedule: "When should this Mac be locked?"
        case .reflection: "What should Curfew ask you?"
        case .permissions: "Let Curfew lock this Mac."
        case .warnings: "When should warnings start?"
        case .background: "Stay locked after a restart."
        case .integrations: "Start work blocks from your tools."
        case .ready: "This Mac is ready."
        }
    }
}
