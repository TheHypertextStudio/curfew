import Foundation

/// The words every voice shares, the lines composed from them, and the
/// locale-aware formatting they use.
public extension VoicePack {
    // MARK: Shared vocabulary (the same in every voice)

    var untilCurfewPrefix: String {
        String(
            localized: "until curfew at",
            bundle: .module,
            comment: "Countdown prefix preceding the curfew clock time."
        )
    }

    var callItADay: String {
        String(
            localized: "Call it a day",
            bundle: .module,
            comment: "Button label to end the workday early."
        )
    }

    var added: String {
        String(
            localized: "Added",
            bundle: .module,
            comment: "Confirmation label after granting an extension."
        )
    }

    var noExtensionsLeft: String {
        String(
            localized: "No extensions left",
            bundle: .module,
            comment: "Label when weekly extension budget is exhausted."
        )
    }

    var curfewOff: String {
        String(
            localized: "Curfew is off.",
            bundle: .module,
            comment: "Status sentence when enforcement is disabled."
        )
    }

    var noCurfewToday: String {
        String(
            localized: "No curfew today.",
            bundle: .module,
            comment: "Status sentence on a day off."
        )
    }

    var turnOn: String {
        String(
            localized: "Turn on Curfew",
            bundle: .module,
            comment: "Action button to enable enforcement."
        )
    }

    var keepHolding: String {
        String(
            localized: "Keep holding.",
            bundle: .module,
            comment: "Hold-to-confirm progress prompt."
        )
    }

    var overrideHolding: String {
        keepHolding
    }

    var overrideEntry: String {
        String(
            localized: "Need to get back in?",
            bundle: .module,
            comment: "Button opening the override request flow."
        )
    }

    var noOverridesLeft: String {
        String(
            localized: "No overrides left this week",
            bundle: .module,
            comment: "Label when weekly override budget is exhausted."
        )
    }

    var unlockPassed: String {
        String(
            localized: "The unlock time has passed. This Mac is still locked.",
            bundle: .module,
            comment: "Status line when unlock time passed while still locked."
        )
    }

    var unlockUnknown: String {
        String(
            localized: "This Mac stays locked until the schedule lifts.",
            bundle: .module,
            comment: "Status line when unlock time is unknown."
        )
    }

    var uninstallWhileLocked: String {
        String(
            localized: "Uninstall is available once curfew lifts.",
            bundle: .module,
            comment: "Explanation shown when uninstall is attempted during lock."
        )
    }

    var closeOutSave: String {
        String(
            localized: "Save and close",
            bundle: .module,
            comment: "Primary action on evening close-out."
        )
    }

    var closeOutSkip: String {
        String(
            localized: "Skip",
            bundle: .module,
            comment: "Secondary skip action on evening close-out."
        )
    }

    var oneThingYes: String {
        String(
            localized: "Yes",
            bundle: .module,
            comment: "Affirmative answer to the one-thing question."
        )
    }

    var oneThingNo: String {
        String(
            localized: "No",
            bundle: .module,
            comment: "Negative answer to the one-thing question."
        )
    }

    var gateAction: String {
        String(
            localized: "Start the day",
            bundle: .module,
            comment: "Primary action on the Sunrise gate."
        )
    }

    var lastNightPrefix: String {
        String(
            localized: "Last night you left:",
            bundle: .module,
            comment: "Prefix introducing last night's reflection note."
        )
    }

    /// The menu bar's short statuses, without a closing full stop.
    var menuCurfewOff: String {
        String(
            localized: "Curfew is off",
            bundle: .module,
            comment: "Short menu bar status when enforcement is off."
        )
    }

    var menuNoCurfew: String {
        String(
            localized: "No curfew today",
            bundle: .module,
            comment: "Short menu bar status on a day off."
        )
    }

    var menuLocked: String {
        String(localized: "Locked", bundle: .module, comment: "Short menu bar status while locked.")
    }
}
