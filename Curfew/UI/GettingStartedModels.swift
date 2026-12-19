import CurfewKit
import Foundation

/// Every line first-run setup shows, in one place, so the launch words
/// ("curfew", "this Mac", "the Curfew helper") stay consistent and testable.
enum GettingStartedCopy {
    /// Window title. Sentence case, like every other line in setup.
    static let windowTitle = "Set up Curfew"

    static let wordmark = "Curfew"
    static let welcomeTitle = "Curfew ends your work day."
    static let welcomeLine = "At the time you pick, this Mac locks until morning."
    /// The three captions the welcome plays over one day, in order.
    static let introCaptions = [
        "You work.", "At curfew, this Mac locks.", "In the morning it opens again."
    ]
    static let begin = "Get started"
    static let skipIntro = "Skip intro"
    static let watchAgain = "Watch again"

    static let scheduleTitle = "When should your day end?"
    static let curfewLabel = "Curfew time"
    static let unlockLabel = "Unlock time"
    static let daysLabel = "Days that lock"
    static let pickADay = "Pick at least one day."
    static let earlier = "Earlier"
    static let later = "Later"
    static let useSchedule = "Use this schedule"
    /// The small link that keeps the explicit "no automatic schedule" choice.
    static let noScheduleYet = "No schedule yet"
    static let noScheduleYetHint = "Skips the schedule. Set a curfew any time in Schedule."

    static let notificationsTitle = "Notifications"
    static let notificationsReason = "So you hear about curfew 30, 15, 5 and 1 minute ahead."
    static let helperTitle = "Curfew helper"
    static let helperReason = "So the lock holds even if Curfew is quit."
    static let accessibilityTitle = "Accessibility"
    static let accessibilityReason = "So the lock holds when shortcuts try to get past it."
    /// The one line under the permission screen's heading.
    static let accessibilityLine = "It needs Accessibility, so shortcuts can't get past it."
    static let waitingForAccess = "Waiting for System Settings"
    static let allowed = "Allowed"
    /// The two optional asks, as the rows that offer them.
    static let notificationsAsk = "Warnings before curfew"
    static let helperAsk = "Keep the lock if Curfew is quit"
    static let openSystemSettings = "Open System Settings"
    static let dragInstruction = "Drag Curfew into the list"

    /// Said once, plainly, when this build has a helper and it is not installed.
    static let helperAbsentNote =
        "Without the Curfew helper, force quitting Curfew ends the lock early."

    static let previewLock = "Preview the lock"
    static let endPreview = "End preview"

    static let signIn = "Sign in"

    static let accountTitle = "Sign in to Curfew"
    static let accountLine = "Your schedule and questions come with you."
    /// The account offer: what signing in adds, then what staying local keeps.
    static let accountLines: [(symbol: String, text: String)] = [
        ("arrow.triangle.2.circlepath", "Your schedule and questions on every Mac."),
        ("iphone", "Curfew's controls on your phone."),
        ("lock.laptopcomputer", "Or keep everything on this Mac.")
    ]
    static let accountFailed = "Sign in didn't finish. Try again, or use this Mac only."
    static let accountSignedIn = "Signed in. Your settings are on their way."
    static let useLocally = "Use on this Mac only"
    static let useLocallyHint = "Everything works on this Mac. Sync and phone controls need an account."
    static let haveLicenceKey = "I have a licence key"
    static let licenceKeyPlaceholder = "Paste your licence key"
    static let licenceActive = "Curfew Plus is active"

    static let pitchTitle = "What Curfew does"
    /// The pitch: three lines, each with its symbol.
    static let pitchLines: [(symbol: String, text: String)] = [
        ("moon.stars", "Locks this Mac at bedtime."),
        ("sunrise", "Opens it in the morning with one question."),
        ("square.stack.3d.up", "Keeps work time to the apps you need.")
    ]

    static let weeknightsLabel = "Sunday to Thursday"
    static let weekendLabel = "Friday and Saturday"
    static let weekdayMorningsLabel = "Monday to Friday"
    static let weekendMorningsLabel = "Saturday and Sunday"

    static let reflectionTitle = "At curfew, a few questions."
    static let reflectionOffLine = "No questions. This Mac just locks."
    static let sunriseTitle = "When should your day start?"
    static let sunriseOffLine = "No questions. This Mac just opens."

    static let warningsTitle = "When should warnings start?"
    static func warningsLine(_ intervals: WarningIntervals) -> String {
        let minutes = WarningPreset.minutes(intervals)
        let list = minutes.dropLast().map(String.init).joined(separator: ", ")
            + " and \(minutes.last ?? 1)"
        return "Warnings at \(list) minutes before curfew."
    }

    static let integrationsTitle = "Start work blocks from your tools"
    static let docketName = "Docket"
    static let docketLine = "Starting a task starts a work block."
    static let calendarName = "Calendar"
    static let calendarLine = "Events on one calendar start work blocks."
    static let connect = "Connect"
    static let chooseCalendar = "Choose"

    static let backgroundTitle = "Keep Curfew running"
    static let openAtLogin = "Open at login"
    static let openAtLoginLine = "So the lock holds after a restart."
    static let menuBarIcon = "Show in the menu bar"
    static let menuBarIconLine = "See the time left at a glance."

    static let openCurfew = "Open Curfew"
    static let back = "Back"

    static let immediateLockTitle = "This Mac locks right away"
    static let immediateLockMessage =
        "It's already curfew, so finishing setup locks this Mac now."
    static let immediateLockConfirm = "Finish and lock"
    static let immediateLockCancel = "Change the times"

    static func optionalTitle(count: Int) -> String {
        count == 1 ? "One more. It's optional." : "Two more. Both optional."
    }

    /// The days that lock, in words: "Weekdays", "Every day", a run such as
    /// "Monday to Thursday", or the days listed.
    static func dayPhrase(_ days: Set<Weekday>, calendar: Calendar = .current) -> String {
        let week: [Weekday] = [
            .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
        ]
        let positions = week.indices.filter { days.contains(week[$0]) }
        let names = positions.map { calendar.weekdaySymbols[week[$0].rawValue - 1] }
        guard let first = names.first, let last = names.last else { return "No days" }
        if positions.count == week.count {
            return "Every day"
        }
        if positions == Array(0 ... 4) {
            return "Weekdays"
        }
        if names.count == 1 {
            return first
        }
        let isRun = zip(positions, positions.dropFirst()).allSatisfy { $1 == $0 + 1 }
        if isRun, names.count > 2 {
            return "\(first) to \(last)"
        }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// Step 3's statement of when this Mac next locks. Times come from the
    /// locale formatter; never a hard-coded 24-hour string.
    static func readyLine(curfew: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let curfew else {
            return "No curfew is set."
        }
        let time = curfew.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(curfew, inSameDayAs: now) {
            let hour = calendar.component(.hour, from: curfew)
            return hour >= 17 ? "Curfew locks tonight at \(time)." : "Curfew locks today at \(time)."
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(curfew, inSameDayAs: tomorrow) {
            return "Curfew locks tomorrow at \(time)."
        }
        return "Curfew locks \(curfew.formatted(.dateTime.weekday(.wide))) at \(time)."
    }
}

/// One screen of first-run setup.
///
/// `Int`-backed because persisted progress keys off `rawValue`. Values already
/// saved on some Macs never move; new screens take new values and ``order``
/// says where they sit. `extras` is kept only so old saved progress still
/// decodes: the account screen that replaced it comes first now.
enum FirstRunStep: Int, CaseIterable, Identifiable {
    /// When should your day end?
    case schedule
    /// Accessibility, the one required grant.
    case permissions
    /// Setup is committed; states tonight's curfew, then opens Curfew.
    case ready
    /// Retired: the old closing offer. Saved progress on it resumes at `ready`.
    case extras
    /// The illustrated welcome.
    case welcome
    /// Notifications and the Curfew helper, both optional.
    case optional
    /// Sign in, use this Mac only, or enter a licence key. Always first.
    case account
    /// What Curfew does, in three lines.
    case pitch
    /// The questions at the end of the day, with presets and a preview.
    case reflection
    /// When this Mac opens again, and the morning questions.
    case sunrise
    /// When the warnings before curfew start.
    case warnings
    /// Optional tools that start work blocks, such as Docket.
    case integrations
    /// Open at login and the menu bar icon.
    case background

    /// The screens in the order a person meets them.
    static let order: [FirstRunStep] = [
        .account, .welcome, .pitch, .schedule, .reflection, .sunrise, .permissions,
        .warnings, .optional, .integrations, .background, .ready
    ]

    /// Screens that come after setup is committed (enforcement armed). A
    /// person who quits on one of these comes back to it.
    static let afterCommit: Set<FirstRunStep> = [
        .warnings, .optional, .integrations, .background, .ready, .extras
    ]

    var id: Int {
        rawValue
    }

    /// Where the screen sits in ``order``. The retired `extras` sits with `ready`.
    var position: Int {
        Self.order.firstIndex(of: self == .extras ? .ready : self) ?? 0
    }

    var title: String {
        switch self {
        case .account: GettingStartedCopy.accountTitle
        case .welcome: GettingStartedCopy.welcomeTitle
        case .pitch: GettingStartedCopy.pitchTitle
        case .schedule: GettingStartedCopy.scheduleTitle
        case .reflection: GettingStartedCopy.reflectionTitle
        case .sunrise: GettingStartedCopy.sunriseTitle
        case .permissions: "Let Curfew hold the lock."
        case .warnings: GettingStartedCopy.warningsTitle
        case .optional: GettingStartedCopy.optionalTitle(count: 2)
        case .integrations: GettingStartedCopy.integrationsTitle
        case .background: GettingStartedCopy.backgroundTitle
        case .ready, .extras: "You're set."
        }
    }
}

/// alone: pressing Continue is the skip.
enum SetupOptionalAsk: Equatable {
    case notifications
    case helper

    /// The asks still worth making, notifications first. One already answered
    /// is not asked again, and builds without the Curfew helper never offer it.
    static func offered(
        notifications: SetupPermissionStatus, helper: SetupHelperStatus, showsHelper: Bool
    ) -> [SetupOptionalAsk] {
        var asks: [SetupOptionalAsk] = []
        if notifications == .notAsked {
            asks.append(.notifications)
        }
        if showsHelper, helper != .installed {
            asks.append(.helper)
        }
        return asks
    }
}
