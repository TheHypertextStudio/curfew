import CurfewKit
import Foundation

extension GettingStartedCopy {
    static let reflectionTitle = String(
        localized: "At curfew, a few questions.",
        comment: "Onboarding reflection step title."
    )
    static let reflectionOffLine = String(
        localized: "No questions. This Mac just locks.",
        comment: "Onboarding reflection off summary."
    )
    static let sunriseTitle = String(
        localized: "When should your day start?",
        comment: "Onboarding sunrise step title."
    )
    static let sunriseOffLine = String(
        localized: "No questions. This Mac just opens.",
        comment: "Onboarding sunrise off summary."
    )

    static let warningsTitle = String(
        localized: "When should warnings start?",
        comment: "Onboarding warnings step title."
    )
    static func warningsLine(
        _ intervals: WarningIntervals,
        locale: Locale = .current
    ) -> String {
        let minutes = WarningPreset.minutes(intervals)
            .map { $0.formatted(.number.grouping(.never).locale(locale)) }
        let list = minutes.formatted(.list(type: .and).locale(locale))
        return String(
            localized: "Warnings at \(list) minutes before curfew.",
            locale: locale,
            comment: "Onboarding warning thresholds summary."
        )
    }

    static let integrationsTitle = String(
        localized: "Start work blocks from your tools",
        comment: "Onboarding integrations title."
    )
    static let docketName = String(localized: "Docket", comment: "Integration name.")
    static let docketLine = String(
        localized: "Starting a task starts a work block.",
        comment: "Docket integration summary."
    )
    static let calendarName = String(localized: "Calendar", comment: "Integration name.")
    static let calendarLine = String(
        localized: "Events on one calendar start work blocks.",
        comment: "Calendar integration summary."
    )
    static let connect = String(localized: "Connect", comment: "Connect integration button.")
    static let chooseCalendar = String(localized: "Choose", comment: "Choose calendar button.")

    static let backgroundTitle = String(
        localized: "Keep Curfew running",
        comment: "Onboarding background step title."
    )
    static let openAtLogin = String(localized: "Open at login", comment: "Open at login label.")
    static let openAtLoginLine = String(
        localized: "So this Mac still locks after a restart.",
        comment: "Open at login explanation."
    )
    static let menuBarIcon = String(
        localized: "Show in the menu bar",
        comment: "Menu bar icon label."
    )
    static let menuBarIconLine = String(
        localized: "See the time left at a glance.",
        comment: "Menu bar icon explanation."
    )

    static let openCurfew = String(localized: "Open Curfew", comment: "Finish onboarding button.")
    static let back = String(localized: "Back", comment: "Onboarding back button.")

    static let immediateLockTitle = String(
        localized: "This Mac locks right away",
        comment: "Onboarding immediate lock confirmation title."
    )
    static let immediateLockMessage = String(
        localized: "It's already curfew, so finishing setup locks this Mac now.",
        comment: "Onboarding immediate lock confirmation message."
    )
    static let immediateLockConfirm = String(
        localized: "Finish and lock",
        comment: "Onboarding immediate lock confirm button."
    )
    static let immediateLockCancel = String(
        localized: "Change the times",
        comment: "Onboarding immediate lock cancel button."
    )

    static func optionalTitle(count: Int) -> String {
        count == 1
            ? String(
                localized: "One more. It's optional.",
                comment: "Onboarding title for one optional step."
            )
            : String(
                localized: "Two more. Both optional.",
                comment: "Onboarding title for two optional steps."
            )
    }

    /// The days that lock, in words: "Weekdays", "Every day", a run such as
    /// "Monday to Thursday", or the days listed.
    static func dayPhrase(_ days: Set<Weekday>, calendar: Calendar = .current) -> String {
        let week: [Weekday] = [
            .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday
        ]
        let positions = week.indices.filter { days.contains(week[$0]) }
        let names = positions.map { calendar.weekdaySymbols[week[$0].rawValue - 1] }
        guard let first = names.first, let last = names.last else {
            return String(localized: "No days", comment: "Empty weekday selection label.")
        }
        if positions.count == week.count {
            return String(localized: "Every day", comment: "All-days selection label.")
        }
        if positions == Array(0 ... 4) {
            return String(localized: "Weekdays", comment: "Monday through Friday selection label.")
        }
        if names.count == 1 {
            return first
        }
        let isRun = zip(positions, positions.dropFirst()).allSatisfy { $1 == $0 + 1 }
        if isRun, names.count > 2 {
            return String(localized: "\(first) to \(last)", comment: "Contiguous weekday range.")
        }
        return names.formatted(.list(type: .and))
    }

    /// Step 3's statement of when this Mac next locks. Times come from the
    /// locale formatter; never a hard-coded 24-hour string.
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
                    localized: "Curfew locks tonight at \(time).",
                    comment: "Ready line for tonight's curfew."
                )
                : String(
                    localized: "Curfew locks today at \(time).",
                    comment: "Ready line for today's curfew."
                )
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(curfew, inSameDayAs: tomorrow) {
            return String(
                localized: "Curfew locks tomorrow at \(time).",
                comment: "Ready line for tomorrow's curfew."
            )
        }
        let weekday = curfew.formatted(.dateTime.weekday(.wide))
        return String(
            localized: "Curfew locks \(weekday) at \(time).",
            comment: "Ready line for a later weekday curfew."
        )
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
    /// Sign in, use this Mac only, or enter a license key. Always first.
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
        case .permissions: String(
                localized: "Let Curfew lock this Mac.",
                comment: "Onboarding permissions step title."
            )
        case .warnings: GettingStartedCopy.warningsTitle
        case .optional: GettingStartedCopy.optionalTitle(count: 2)
        case .integrations: GettingStartedCopy.integrationsTitle
        case .background: GettingStartedCopy.backgroundTitle
        case .ready, .extras: String(
                localized: "You're set.",
                comment: "Onboarding completion step title."
            )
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
