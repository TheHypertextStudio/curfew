import Foundation

/// The words every voice shares, the lines composed from them, and the
/// locale-aware formatting they use.
public extension VoicePack {
    // MARK: Shared vocabulary (the same in every voice)

    var untilCurfewPrefix: String {
        "until curfew at"
    }

    var callItADay: String {
        "Call it a day"
    }

    var added: String {
        "Added"
    }

    var noExtensionsLeft: String {
        "No extensions left"
    }

    var curfewOff: String {
        "Curfew is off."
    }

    var noCurfewToday: String {
        "No curfew today."
    }

    var turnOn: String {
        "Turn on Curfew"
    }

    var keepHolding: String {
        "Keep holding."
    }

    var overrideHolding: String {
        keepHolding
    }

    var overrideEntry: String {
        "Need to get back in?"
    }

    var noOverridesLeft: String {
        "No overrides left this week"
    }

    var unlockPassed: String {
        "The unlock time has passed. This Mac is still locked."
    }

    var unlockUnknown: String {
        "This Mac stays locked until the schedule lifts."
    }

    var uninstallWhileLocked: String {
        "Uninstall is available once curfew lifts."
    }

    var closeOutSave: String {
        "Save and close"
    }

    var closeOutSkip: String {
        "Skip"
    }

    var oneThingYes: String {
        "Yes"
    }

    var oneThingNo: String {
        "No"
    }

    var gateAction: String {
        "Start the day"
    }

    var lastNightPrefix: String {
        "Last night you left:"
    }

    /// The menu bar's short statuses, without a closing full stop.
    var menuCurfewOff: String {
        "Curfew is off"
    }

    var menuNoCurfew: String {
        "No curfew today"
    }

    var menuLocked: String {
        "Locked"
    }

    // MARK: Composed lines

    /// The line under the warning countdown for `stage`; nil outside warnings.
    func stageLine(_ stage: WarningStage) -> String? {
        switch stage {
        case .thirtyMinutes: thirtyMinuteLine
        case .fifteenMinutes: fifteenMinuteLine
        case .fiveMinutes, .twoMinutes: fiveMinuteLine
        case .oneMinute: lastMinuteLine
        case .none, .lockout: nil
        }
    }

    /// The notification title: "30 minutes to curfew".
    func warningTitle(minutes: Int) -> String {
        "\(Self.minutes(max(1, minutes))) to curfew"
    }

    /// Today, under the countdown: "until curfew at 6:00 PM".
    func untilCurfew(
        _ curfew: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        "\(untilCurfewPrefix) \(Self.time(curfew, locale: locale, timeZone: timeZone))"
    }

    /// The lock's line: "Unlocks at 7:00 AM".
    func unlocksAt(
        _ unlock: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        "Unlocks at \(Self.time(unlock, locale: locale, timeZone: timeZone))"
    }

    /// What VoiceOver hears as the lock appears: "This Mac is locked until 7:00 AM."
    func lockedSummary(
        until unlock: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        "This Mac is locked until \(Self.time(unlock, locale: locale, timeZone: timeZone))."
    }

    /// What VoiceOver hears in the lead-in: "This Mac unlocks in 12 minutes."
    func leadInSummary(minutes: Int) -> String {
        "This Mac unlocks in \(Self.minutes(max(1, minutes)))."
    }

    /// The Sunrise lead-in's line: "Unlocks in 12 minutes". Never "0 minutes".
    func unlocksIn(minutes: Int) -> String {
        "Unlocks in \(Self.minutes(max(1, minutes)))"
    }

    /// More time on Today, and the notification's quick action.
    func moreTime(minutes: Int) -> String {
        minutes == 1 ? "1 more minute" : "\(minutes) more minutes"
    }

    /// While holding for more time: "Keep holding. 2 left this week".
    func holdingWithRemaining(_ remaining: Int) -> String {
        "\(keepHolding) \(remaining) left this week"
    }

    func lastNight(_ note: String) -> String {
        "\(lastNightPrefix) \(note)"
    }

    /// The menu bar's status while working: "Curfew at 6:00 PM".
    func curfewAt(_ time: String) -> String {
        "Curfew at \(time)"
    }

    /// The menu bar's status in the warning half hour: "Curfew in 5 minutes".
    func curfewIn(minutes: Int) -> String {
        "Curfew in \(Self.minutes(max(1, minutes)))"
    }

    /// The menu bar's status while locked: "Locked until 7:00 AM".
    func lockedUntil(_ time: String) -> String {
        "Locked until \(time)"
    }

    /// While an override holds the lock open: "Override until 9:30 PM".
    func overrideUntil(_ time: String) -> String {
        "Override until \(time)"
    }

    func laterCurfew(startingOn day: String) -> String {
        "Your later curfew starts \(day). Until then, the old one stands."
    }

    func earlierCurfew(startingOn day: String) -> String {
        "Your earlier curfew starts \(day)."
    }

    /// Progress toward the override's minimum length: "32 of 50 characters".
    func overrideProgress(count: Int, minimum: Int) -> String {
        "\(count) of \(minimum) characters"
    }

    /// While the override cools off: "You can unlock in 4:59".
    func overrideCoolingOff(seconds: Int) -> String {
        let seconds = max(0, seconds)
        return String(format: "You can unlock in %d:%02d", seconds / 60, seconds % 60)
    }

    /// The override's hold to confirm: "Hold to unlock for 15 minutes".
    func overrideHold(minutes: Int) -> String {
        "Hold to unlock for \(Self.minutes(minutes))"
    }

    /// Every line that takes no argument, for rule checks.
    var everyFixedLine: [String] {
        [
            untilCurfewPrefix, callItADay, added, noExtensionsLeft, curfewOff,
            noCurfewToday, turnOn, keepHolding, menuCurfewOff, menuNoCurfew, menuLocked,
            thirtyMinuteLine, fifteenMinuteLine, fiveMinuteLine, lastMinuteLine, presenceTitle,
            presenceBody, lockedHeadline, overrideEntry, overrideQuestion, overrideHolding,
            noOverridesLeft, released, unlockPassed, unlockUnknown, uninstallWhileLocked,
            closeOutTitle, closeOutSubtitle, closeOutSave, closeOutSkip, oneThingQuestion,
            oneThingYes, oneThingNo, noQuestionsTitle, noQuestionsDetail, leadInHeadline,
            gateHeadline, gateQuestion, gateAction, lastNightPrefix
        ]
    }

    /// The lines written for this pack, as opposed to the shared vocabulary.
    var voiceLines: [String] {
        [
            thirtyMinuteLine, fifteenMinuteLine, fiveMinuteLine, lastMinuteLine, presenceTitle,
            presenceBody, lockedHeadline, overrideQuestion, released, closeOutTitle,
            closeOutSubtitle, oneThingQuestion, noQuestionsTitle, noQuestionsDetail,
            leadInHeadline, gateHeadline, gateQuestion
        ]
    }

    // MARK: Formatting

    /// A clock time in the person's locale, e.g. "6:00 PM" or "18:00".
    static func time(
        _ date: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// A duration as VoiceOver should say it, e.g. "2 hours, 30 minutes".
    static func spokenDuration(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = interval >= 3600 ? [.hour, .minute] : [.minute]
        let rounded = (max(interval, 60) / 60).rounded(.up) * 60
        return formatter.string(from: rounded) ?? ""
    }

    private static func minutes(_ count: Int) -> String {
        count == 1 ? "1 minute" : "\(count) minutes"
    }
}
