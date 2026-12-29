import CurfewKit
import Foundation

/// Settings sentences that are built from values, kept here so they can be
/// tested and read in one place.
enum SettingsCopy {
    static let shutdownPermissionReason = String(
        localized: """
        Curfew shuts this Mac down through System Events, so macOS asks for permission \
        when you turn this on.
        """,
        comment: "Explanation shown before requesting Automation permission."
    )
    static let shutdownPermissionDenied = String(
        localized: "macOS won't let Curfew shut this Mac down yet.",
        comment: "Status shown when Automation permission is denied."
    )

    static func warningSummary(_ intervals: WarningIntervals) -> String {
        let minutes = [
            intervals.thirtyMinutes, intervals.fifteenMinutes, intervals.fiveMinutes,
            intervals.twoMinutes, intervals.oneMinute
        ].map { $0.formatted(.number.grouping(.never)) }
        let list = minutes.formatted(.list(type: .and))
        return String(
            localized: "Curfew warns you \(list) minutes before curfew.",
            comment: "Summary listing the warning minute thresholds before curfew."
        )
    }
}

/// Ports, poll times and raw identifiers are for whoever is building Curfew,
/// not for the person using it. They appear in the development flavor, or
/// in any build launched with `CURFEW_DIAGNOSTICS=1`.
enum SettingsDeveloperDetail {
    static let isVisible = resolve(
        flavor: .current, environment: ProcessInfo.processInfo.environment
    )

    static func resolve(flavor: CurfewFlavor, environment: [String: String]) -> Bool {
        flavor == .development || environment["CURFEW_DIAGNOSTICS"] == "1"
    }
}

/// Words for the questions editor. Morning questions belong to Sunrise;
/// evening questions are asked at curfew.
enum ReflectionPromptsCopy {
    static let gatesTitle = String(
        localized: "Questions",
        comment: "Reflection questions editor heading."
    )
    static let askAtSunrise = String(
        localized: "Ask at Sunrise",
        comment: "Toggle enabling morning reflection questions."
    )
    static let askAtCurfew = String(
        localized: "Ask at curfew",
        comment: "Toggle enabling evening reflection questions."
    )
    static let sunriseTitle = String(
        localized: "Sunrise questions",
        comment: "Section title for morning questions."
    )
    static let curfewTitle = String(
        localized: "Curfew questions",
        comment: "Section title for evening questions."
    )
    static let defaultsTitle = String(
        localized: "Default questions",
        comment: "Row title for restoring default questions."
    )
    static let defaultsSubtitle = String(
        localized: "Start over with the questions Curfew comes with.",
        comment: "Subtitle for restoring default questions."
    )
    static let restoreButton = String(
        localized: "Restore defaults…",
        comment: "Button restoring default reflection questions."
    )
    static let restoreTitle = String(
        localized: "Replace your questions with the defaults?",
        comment: "Confirmation alert title for restoring default questions."
    )
    static let restoreMessage = String(
        localized: """
        Every question you wrote or changed is replaced, and both switches turn back on. \
        This can't be undone.
        """,
        comment: "Confirmation alert body for restoring default questions."
    )
    static let restoreConfirm = String(
        localized: "Replace questions",
        comment: "Confirmation button replacing questions."
    )
    static let addQuestion = String(
        localized: "Add a question",
        comment: "Button adding a new reflection question."
    )
    static let emptyQuestion = String(
        localized: "Write a question, or remove this one.",
        comment: "Validation message for an empty question."
    )
    static let claudeTitle = String(
        localized: "Read your reflections in Claude",
        comment: "Row title describing AI reflection access."
    )
    static let claudeDetail = String(
        localized: """
        Connected AI assistants can read your reflections but cannot edit them. \
        Your assistant may send them to its own service.
        """,
        comment: "Detail explaining AI reflection read access."
    )
    static let claudeButton = String(
        localized: "Manage AI access…",
        comment: "Button opening AI integration settings."
    )
}
