import CurfewAtmosphere
import CurfewKit
import SwiftUI
import WidgetKit

/// Visual layout face offered in Edit Widget.
enum CurfewWidgetFaceStyle: String, CaseIterable, Sendable {
    case horizon
    case studio
    case broadsheet
    case orbital

    /// Whether this desktop widget face is part of Curfew Plus.
    var requiresPlus: Bool {
        self != .horizon
    }

    /// Resolves a Plus-gated face style to `.horizon` when Plus is not active.
    func effective(isPlusUnlocked: Bool) -> Self {
        requiresPlus && !isPlusUnlocked ? .horizon : self
    }
}

/// Per-widget sky palette choice stored by Edit Widget configuration.
enum CurfewWidgetPaletteChoice: String, CaseIterable, Sendable {
    case matchApp
    case sundown
    case warmAmber
    case coolTwilight
    case kyoto
    case pacificFog
    case forest
    case eclipse
    case aurora

    func resolvedPalette(
        appPalette: RestAppearancePreferences.Palette
    ) -> RestAppearancePreferences.Palette {
        switch self {
        case .matchApp: appPalette
        case .sundown: .sundown
        case .warmAmber: .warmAmber
        case .coolTwilight: .coolTwilight
        case .kyoto: .kyoto
        case .pacificFog: .pacificFog
        case .forest: .forest
        case .eclipse: .eclipse
        case .aurora: .aurora
        }
    }
}

/// What the widget says for one moment, free of WidgetKit so it can be
/// tested and rendered anywhere.
struct CurfewWidgetPresentation: Equatable {
    enum Phase: String {
        case working
        case warning
        case locked
        case released
        case dayOff = "day_off"
    }

    let phase: Phase
    /// Big rounded numerals: "2:30" before curfew, otherwise a short word.
    let headline: String
    /// Whether the headline is a countdown (numerals) or words.
    let headlineIsCountdown: Bool
    /// "until curfew at 6:00 PM", "Unlocks at 7:00 AM", "No curfew today."
    let line: String
    /// Height of the sun above the horizon, 0 (at the line) to 1. `nil`
    /// hides the sun entirely, as it does while this Mac is locked.
    let sunHeight: Double?
    /// One sentence VoiceOver reads for the whole widget.
    let accessibilityLabel: String
    /// Live countdown interval rendered by WidgetKit when the countdown is
    /// actively running; `nil` falls back to the static `headline` string.
    let liveCountdownRange: ClosedRange<Date>?
    /// True when an hours-based countdown is paused while the user is idle.
    let isPaused: Bool
    /// Sky palette mirrored from Settings.
    let palette: RestAppearancePreferences.Palette
    /// SF Symbol shown beside the ground status line.
    let statusSymbol: String
    /// Visual sky mood derived from phase, sun height, and pause state.
    let skyMood: CurfewWidgetSkyMood
    /// Instant this entry represents, used for tonight's real moon phase.
    let date: Date
    /// Resolved voice pack shaping the headline and status line.
    let voice: CurfewWidgetVoice
    /// Clamped progress through the night window (`0.18 ... 0.82`) so the
    /// Orbital moon arches aloft instead of pinning to the horizon corner.
    let nightProgress: Double

    /// Shows the compact "More time" action only on Medium widgets during an
    /// active (non-paused) warning window.
    func showsMoreTimeAction(isMedium: Bool) -> Bool {
        isMedium && phase == .warning && !isPaused
    }

    /// Clamped progress through the waking day (`0` at start, `1` at curfew/locked).
    var dayProgress: Double {
        switch phase {
        case .working, .warning:
            min(1, max(0, 1 - (sunHeight ?? 0.5)))
        case .locked:
            1
        case .released:
            0.85
        case .dayOff:
            0
        }
    }

    /// Plain sentence-case state label shared by alternate widget faces.
    var phaseLabel: String {
        if isPaused, phase == .working || phase == .warning {
            return CurfewWidgetStrings.string(
                "Paused",
                comment: "Badge indicating an hours-based countdown is paused."
            )
        }
        return switch phase {
        case .working: CopyDeck.Phase.working
        case .warning: CurfewWidgetStrings.string(
                "Curfew soon",
                comment: "Widget phase label shown during the warning window before curfew."
            )
        case .locked: CopyDeck.Phase.locked
        case .released: CurfewWidgetStrings.string(
                "Unlocked",
                comment: "Control Center label while released past curfew."
            )
        case .dayOff: CopyDeck.Phase.dayOff
        }
    }

    /// The day the sun's height is measured against when the waking day's
    /// length is unknown.
    static let dayLengthMinutes = 8 * 60

    init(
        phase rawPhase: String,
        minutesRemaining: Int,
        lockDate: Date?,
        unlockDate: Date?,
        dayMinutes: Int = dayLengthMinutes,
        countdownRange: Range<Date>? = nil,
        isCountdownPaused: Bool = false,
        palette: RestAppearancePreferences.Palette = .sundown,
        voice: CurfewWidgetVoice = .standard,
        customLockedHeadline: String? = nil,
        date: Date = Date(),
        locale: Locale = .autoupdatingCurrent,
        timeFormatter: ((Date) -> String)? = nil
    ) {
        let phase = Phase(rawValue: rawPhase) ?? .working
        self.phase = phase
        self.isPaused = isCountdownPaused
        self.palette = palette
        self.voice = voice
        self.date = date
        self.nightProgress = Self.resolveNightProgress(
            date: date, lockDate: lockDate, unlockDate: unlockDate
        )

        let formatTime: (Date) -> String = timeFormatter ?? {
            VoicePack.time($0, locale: locale)
        }
        let resolved = Self.resolve(Input(
            phase: phase,
            minutesRemaining: minutesRemaining,
            formattedLock: lockDate.map(formatTime),
            formattedUnlock: unlockDate.map(formatTime),
            dayMinutes: dayMinutes,
            countdownRange: countdownRange,
            isCountdownPaused: isCountdownPaused,
            voice: voice,
            customLockedHeadline: customLockedHeadline,
            locale: locale
        ))
        self.headline = resolved.headline
        self.headlineIsCountdown = resolved.headlineIsCountdown
        self.line = resolved.line
        self.sunHeight = resolved.sunHeight
        self.accessibilityLabel = resolved.accessibilityLabel
        self.liveCountdownRange = resolved.liveCountdownRange
        self.statusSymbol = resolved.statusSymbol
        self.skyMood = CurfewWidgetSkyMood(
            phase: phase, sunHeight: resolved.sunHeight, isPaused: isCountdownPaused
        )
    }

    private struct Input {
        let phase: Phase
        let minutesRemaining: Int
        let formattedLock: String?
        let formattedUnlock: String?
        let dayMinutes: Int
        let countdownRange: Range<Date>?
        let isCountdownPaused: Bool
        let voice: CurfewWidgetVoice
        let customLockedHeadline: String?
        let locale: Locale
    }

    private struct Resolved {
        let headline: String
        let headlineIsCountdown: Bool
        let line: String
        let sunHeight: Double?
        let accessibilityLabel: String
        let liveCountdownRange: ClosedRange<Date>?
        let statusSymbol: String
    }

    private static func resolve(_ input: Input) -> Resolved {
        switch input.phase {
        case .working, .warning: resolveActive(input)
        case .locked: resolveLocked(input)
        case .released: resolveReleased(input)
        case .dayOff: resolveDayOff(input)
        }
    }

    private static func resolveActive(_ input: Input) -> Resolved {
        let locale = input.locale
        let minutes = max(0, input.minutesRemaining)
        let line = CurfewWidgetVoiceCopy.activeLine(
            voice: input.voice,
            isWarning: input.phase == .warning,
            formattedLock: input.formattedLock,
            locale: locale
        )
        let duration = spokenDuration(minutes: minutes, locale: locale)
        return Resolved(
            headline: countdown(minutes: minutes, locale: locale),
            headlineIsCountdown: true,
            line: line,
            sunHeight: min(1, Double(minutes) / Double(max(1, input.dayMinutes))),
            accessibilityLabel: CurfewWidgetStrings.string(
                "\(duration) \(line).",
                locale: locale,
                comment: "Widget VoiceOver announcement combining remaining duration and curfew line."
            ),
            liveCountdownRange: nil,
            statusSymbol: input.isCountdownPaused ? "pause.circle" : "sunset"
        )
    }

    private static func resolveLocked(_ input: Input) -> Resolved {
        let locale = input.locale
        let line = CurfewWidgetVoiceCopy.lockedLine(
            voice: input.voice,
            formattedUnlock: input.formattedUnlock,
            locale: locale
        )
        let headline = CurfewWidgetVoiceCopy.lockedHeadline(
            voice: input.voice,
            customHeadline: input.customLockedHeadline,
            locale: locale
        )
        return Resolved(
            headline: headline,
            headlineIsCountdown: false,
            line: line,
            sunHeight: nil,
            accessibilityLabel: CurfewWidgetStrings.string(
                "Locked. \(line).",
                locale: locale,
                comment: "Widget VoiceOver announcement while locked."
            ),
            liveCountdownRange: nil,
            statusSymbol: input.formattedUnlock == nil ? "moon.stars" : "sunrise"
        )
    }

    private static func resolveReleased(_ input: Input) -> Resolved {
        let locale = input.locale
        let copy = CurfewWidgetVoiceCopy.releasedCopy(
            voice: input.voice,
            formattedUnlock: input.formattedUnlock,
            locale: locale
        )
        return Resolved(
            headline: copy.headline,
            headlineIsCountdown: false,
            line: copy.line,
            sunHeight: 1,
            accessibilityLabel: CurfewWidgetStrings.string(
                "Unlocked. \(copy.line).",
                locale: locale,
                comment: "Widget VoiceOver announcement while released."
            ),
            liveCountdownRange: nil,
            statusSymbol: "lock.open"
        )
    }

    private static func resolveDayOff(_ input: Input) -> Resolved {
        let copy = CurfewWidgetVoiceCopy.dayOffCopy(voice: input.voice, locale: input.locale)
        return Resolved(
            headline: copy.headline,
            headlineIsCountdown: false,
            line: copy.line,
            sunHeight: 1,
            accessibilityLabel: CurfewWidgetStrings.string(
                "Day off. No curfew today.",
                locale: input.locale,
                comment: "Widget VoiceOver announcement on a day off."
            ),
            liveCountdownRange: nil,
            statusSymbol: "sun.max"
        )
    }
}

extension CurfewWidgetPresentation {
    /// Hours and minutes as the app shows them: "2:30", "0:05".
    static func countdown(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = max(0, minutes)
        let hoursPart = (clamped / 60).formatted(.number.grouping(.never).locale(locale))
        let minutesPart = (clamped % 60).formatted(
            .number.grouping(.never).precision(.integerLength(2)).locale(locale)
        )
        return "\(hoursPart):\(minutesPart)"
    }

    static func spokenDuration(minutes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = max(0, minutes)
        if clamped == 0 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            let formatter = DateComponentsFormatter()
            formatter.calendar = calendar
            formatter.unitsStyle = .full
            formatter.allowedUnits = [.minute]
            return formatter.string(from: 0) ?? Duration.seconds(0).formatted(
                .units(allowed: [.minutes], width: .wide).locale(locale)
            )
        }
        return VoicePack.spokenDuration(TimeInterval(clamped * 60), locale: locale)
            .replacingOccurrences(of: ", ", with: " ")
    }

    static func resolveNightProgress(
        date: Date,
        lockDate: Date?,
        unlockDate: Date?
    ) -> Double {
        guard let lockDate, let unlockDate, unlockDate > lockDate else { return 0.5 }
        let fraction = date.timeIntervalSince(lockDate) / unlockDate.timeIntervalSince(lockDate)
        return min(0.82, max(0.18, fraction))
    }
}

/// What the Control Center control renders for one moment, kept free of
/// WidgetKit so unit tests can cover every phase and live-countdown gate.
struct CurfewControlPresentation: Equatable {
    let label: String
    let symbolName: String
    let liveCountdownRange: ClosedRange<Date>?

    init(
        phase: String,
        minutesRemaining: Int,
        countdownRange: Range<Date>?,
        isCountdownPaused: Bool,
        locale: Locale = .autoupdatingCurrent
    ) {
        switch phase {
        case "locked":
            self.label = VoicePack.standard.menuLocked
            self.symbolName = "lock.fill"
            self.liveCountdownRange = nil
        case "released":
            self.label = CurfewWidgetStrings.string(
                "Unlocked",
                locale: locale,
                comment: "Control Center label while released past curfew."
            )
            self.symbolName = "lock.open"
            self.liveCountdownRange = nil
        case "day_off":
            self.label = CopyDeck.Phase.dayOff
            self.symbolName = "sun.max"
            self.liveCountdownRange = nil
        default:
            self.label = CurfewWidgetPresentation.countdown(
                minutes: minutesRemaining,
                locale: locale
            )
            self.symbolName = "sun.horizon"
            self.liveCountdownRange = nil
        }
    }
}
