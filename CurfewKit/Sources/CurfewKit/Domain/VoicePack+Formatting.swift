import Foundation

public extension VoicePack {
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
    func warningTitle(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let duration = Self.minutes(max(1, minutes), locale: locale)
        return Self.localized(
            "\(duration) to curfew",
            locale: locale,
            comment: "Warning notification title counting down to curfew."
        )
    }

    /// Today, under the countdown: "until curfew at 6:00 PM".
    func untilCurfew(
        _ curfew: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let time = Self.time(curfew, locale: locale, timeZone: timeZone)
        return Self.localized(
            "until curfew at \(time)",
            locale: locale,
            comment: "Status line beneath countdown naming curfew time."
        )
    }

    /// The lock's line: "Unlocks at 7:00 AM".
    func unlocksAt(
        _ unlock: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let time = Self.time(unlock, locale: locale, timeZone: timeZone)
        return Self.localized(
            "Unlocks at \(time)",
            locale: locale,
            comment: "Lock screen line naming unlock time."
        )
    }

    /// What VoiceOver hears as the lock appears: "This Mac is locked until 7:00 AM."
    func lockedSummary(
        until unlock: Date, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let time = Self.time(unlock, locale: locale, timeZone: timeZone)
        return Self.localized(
            "This Mac is locked until \(time).",
            locale: locale,
            comment: "VoiceOver announcement when the Mac locks."
        )
    }

    /// What VoiceOver hears in the lead-in: "This Mac unlocks in 12 minutes."
    func leadInSummary(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let duration = Self.minutes(max(1, minutes), locale: locale)
        return Self.localized(
            "This Mac unlocks in \(duration).",
            locale: locale,
            comment: "VoiceOver announcement during Sunrise lead-in."
        )
    }

    /// The Sunrise lead-in's line: "Unlocks in 12 minutes". Never "0 minutes".
    func unlocksIn(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let duration = Self.minutes(max(1, minutes), locale: locale)
        return Self.localized(
            "Unlocks in \(duration)",
            locale: locale,
            comment: "Sunrise lead-in countdown line."
        )
    }

    /// More time on Today, and the notification's quick action.
    func moreTime(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "\(minutes) more minute(s)",
            locale: locale,
            comment: "Button label granting extra minutes before curfew."
        )
    }

    /// While holding for more time: "Keep holding. 2 left this week".
    func holdingWithRemaining(_ remaining: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Keep holding. \(remaining) left this week",
            locale: locale,
            comment: "Hold-to-confirm progress showing remaining weekly extensions."
        )
    }

    func lastNight(_ note: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Last night you left: \(note)",
            locale: locale,
            comment: "Morning display of the note saved the previous evening."
        )
    }

    /// The menu bar's status while working: "Curfew at 6:00 PM".
    func curfewAt(_ time: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Curfew at \(time)",
            locale: locale,
            comment: "Menu bar status while working."
        )
    }

    /// The menu bar's status in the warning half hour: "Curfew in 5 minutes".
    func curfewIn(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let duration = Self.minutes(max(1, minutes), locale: locale)
        return Self.localized(
            "Curfew in \(duration)",
            locale: locale,
            comment: "Menu bar status during the warning window."
        )
    }

    /// The menu bar's status while locked: "Locked until 7:00 AM".
    func lockedUntil(_ time: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Locked until \(time)",
            locale: locale,
            comment: "Menu bar status while locked."
        )
    }

    /// While an override holds the lock open: "Override until 9:30 PM".
    func overrideUntil(_ time: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Override until \(time)",
            locale: locale,
            comment: "Status while an override temporarily unlocks the Mac."
        )
    }

    func laterCurfew(startingOn day: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Your later curfew starts \(day). Until then, the old one stands.",
            locale: locale,
            comment: "Notice explaining when a relaxed curfew takes effect."
        )
    }

    func earlierCurfew(startingOn day: String, locale: Locale = .autoupdatingCurrent) -> String {
        Self.localized(
            "Your earlier curfew starts \(day).",
            locale: locale,
            comment: "Notice explaining when a stricter curfew takes effect."
        )
    }

    /// Progress toward the override's minimum length: "32 of 50 characters".
    func overrideProgress(
        count: Int, minimum: Int, locale: Locale = .autoupdatingCurrent
    ) -> String {
        Self.localized(
            "\(count) of \(minimum) characters",
            locale: locale,
            comment: "Override reason length progress."
        )
    }

    /// While the override cools off: "You can unlock in 4:59".
    func overrideCoolingOff(seconds: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = max(0, seconds)
        let minutesPart = (clamped / 60).formatted(.number.grouping(.never).locale(locale))
        let secondsPart = (clamped % 60).formatted(
            .number.grouping(.never).precision(.integerLength(2)).locale(locale)
        )
        let remaining = "\(minutesPart):\(secondsPart)"
        return Self.localized(
            "You can unlock in \(remaining)",
            locale: locale,
            comment: "Override cooldown timer."
        )
    }

    /// The override's hold to confirm: "Hold to unlock for 15 minutes".
    func overrideHold(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let duration = Self.minutes(minutes, locale: locale)
        return Self.localized(
            "Hold to unlock for \(duration)",
            locale: locale,
            comment: "Override hold-to-confirm button label."
        )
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
    static func spokenDuration(
        _ interval: TimeInterval,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = interval >= 3600 ? [.hour, .minute] : [.minute]
        let rounded = (max(interval, 60) / 60).rounded(.up) * 60
        return formatter.string(from: rounded) ?? Duration.seconds(rounded).formatted(
            .units(allowed: [.hours, .minutes], width: .wide).locale(locale)
        )
    }

    private static func minutes(_ count: Int, locale: Locale) -> String {
        localized(
            "\(count) minute(s)",
            locale: locale,
            comment: "Pluralized minute duration."
        )
    }

    private static func localized(
        _ key: String.LocalizationValue,
        locale: Locale,
        comment: StaticString
    ) -> String {
        var resource = LocalizedStringResource(
            key,
            table: "Localizable",
            locale: locale,
            bundle: .atURL(Bundle.module.bundleURL),
            comment: comment
        )
        resource.locale = locale
        return String(localized: resource)
    }
}
