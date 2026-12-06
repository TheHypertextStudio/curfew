import CurfewAtmosphere
import CurfewKit
import Observation
import SwiftUI

/// Which warnings show the notice. The thirty and fifteen minute notices can
/// be dismissed without silencing the next stage; the last five minutes stay.
struct WarningNoticeVisibility {
    private var dismissedStage: WarningStage?

    static func isDismissible(_ stage: WarningStage) -> Bool {
        stage == .thirtyMinutes || stage == .fifteenMinutes
    }

    func shouldShow(_ stage: WarningStage) -> Bool {
        switch stage {
        case .thirtyMinutes, .fifteenMinutes:
            stage != dismissedStage
        case .fiveMinutes, .twoMinutes, .oneMinute:
            true
        case .none, .lockout:
            false
        }
    }

    mutating func dismiss(_ stage: WarningStage) {
        dismissedStage = stage
    }

    mutating func reset() {
        dismissedStage = nil
    }
}

/// When the notice comes and goes without being asked.
enum WarningNoticeLifetime {
    /// Whether there is still a countdown to show. Once it runs out the lock
    /// takes over, and a notice reading 0:00 would only look broken.
    static func isLive(curfew: Date?, now: Date) -> Bool {
        guard let curfew else { return false }
        return curfew > now
    }

    /// How long leaving takes. Reduce Motion drops the slide, so the fade
    /// can be shorter.
    static func leaveDuration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0.15 : 0.22
    }

    /// When the notice starts leaving, so it is gone as the countdown hits zero.
    static func leaveStart(curfew: Date, reduceMotion: Bool) -> Date {
        curfew.addingTimeInterval(-leaveDuration(reduceMotion: reduceMotion))
    }

    /// Seconds an early notice stays while nobody points at it. The menu bar
    /// keeps counting after it goes; the last five minutes stay until the lock.
    static func autoDismissDelay(for stage: WarningStage) -> TimeInterval? {
        WarningNoticeVisibility.isDismissible(stage) ? 20 : nil
    }
}

/// The notice's words: the countdown to curfew and the stage line.
enum WarningNoticeContent {
    /// Minutes and seconds to curfew, "4:59".
    static func countdown(secondsRemaining: Int) -> String {
        let seconds = max(0, secondsRemaining)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// What the countdown counts to, beside it: "until curfew at 10:30 PM".
    /// Without it a countdown such as "15:02" reads as a time of day.
    static func countdownLabel(curfew: Date?, voice: VoicePack = .standard) -> String {
        guard let curfew else { return "until curfew" }
        return voice.untilCurfew(curfew)
    }

    /// The countdown as VoiceOver reads it, "2 minutes to curfew".
    static func spokenCountdown(secondsRemaining: Int, voice: VoicePack = .standard) -> String {
        voice.warningTitle(minutes: Int((Double(max(0, secondsRemaining)) / 60).rounded(.up)))
    }

    /// Today's actions as the notice offers them. The final minute offers
    /// none: there is nothing left to decide, only work to save.
    static func actions(
        for stage: WarningStage, presentation: TodayPresentation
    ) -> TodayPresentation? {
        switch stage {
        case .thirtyMinutes, .fifteenMinutes, .fiveMinutes, .twoMinutes:
            guard presentation.moreTime != nil || presentation.callsItADay else { return nil }
            var actions = presentation
            actions.offersTurnOn = false
            return actions
        case .none, .oneMinute, .lockout:
            return nil
        }
    }
}

/// How loudly the notice speaks. Color is reserved for the stages that need
/// it: the early notices stay neutral, the last five minutes take a yellow
/// accent, and the final minute inverts the panel to warm white with night
/// ink: loud by contrast, never by an error color.
enum WarningNoticeTone: Equatable {
    case steady
    case closing
    case final

    init(_ stage: WarningStage) {
        switch stage {
        case .fiveMinutes, .twoMinutes: self = .closing
        case .oneMinute, .lockout: self = .final
        case .none, .thirtyMinutes, .fifteenMinutes: self = .steady
        }
    }

    /// The color of the symbol and countdown; nil keeps the panel's text color.
    var accent: Color? {
        switch self {
        case .steady: nil
        case .closing: Color(nsColor: .systemYellow)
        case .final: nil
        }
    }

    /// The panel's text color: warm white on night, night ink when inverted.
    var text: Color {
        invertedFill == nil ? SundownPalette.warmWhite : SundownPalette.nightSky
    }

    /// Supporting text, a step quieter than ``text``.
    var supportingText: Color {
        text.opacity(invertedFill == nil ? 0.82 : 0.72)
    }

    /// The inverted panel is near the color of a light desktop, so it needs
    /// a firm night-ink edge to stay louder than the yellow stage there.
    var borderOpacity: Double {
        invertedFill == nil ? 0.12 : 0.55
    }

    /// The light fill that replaces the night panel in the final minute.
    var invertedFill: Color? {
        switch self {
        case .final: SundownPalette.warmWhite
        case .steady, .closing: nil
        }
    }
}

/// Everything one tick asks the notice to show.
struct WarningNoticeRequest: Equatable {
    var stage: WarningStage
    /// The curfew the person will meet; nil when none is ahead.
    var curfew: Date?
    var actions: TodayPresentation?
    var holdDuration: TimeInterval
    var voice: VoicePack
    var palette: HorizonPalette
    /// The demo fixture's fixed clock; nil counts down from the wall clock.
    var pinnedNow: Date?
}

/// What every display's notice shows. The windows are built once and observe
/// this; a tick changes values, never the windows.
@Observable
@MainActor
final class WarningNoticeState {
    var stage: WarningStage = .none
    var curfew: Date?
    /// The demo fixture's fixed clock; nil counts down from the wall clock.
    var pinnedNow: Date?
    /// The voice the stage line is spoken in.
    var voice = VoicePack.standard
    /// The palette its solid panel takes under Reduce Transparency.
    var palette = HorizonPalette.standard
    /// Today's actions as the notice offers them; nil hides the row.
    var actions: TodayPresentation?
    var holdDuration: TimeInterval = 2
    @ObservationIgnored var onDismiss: () -> Void = {}
    @ObservationIgnored var onOpen: () -> Void = {}
    @ObservationIgnored var onMoreTime: () -> Void = {}
    @ObservationIgnored var onCallItADay: () -> Void = {}
    /// Pointer over the notice or keyboard in it: hold off leaving.
    @ObservationIgnored var onAttentionChange: (Bool) -> Void = { _ in }

    func apply(_ request: WarningNoticeRequest) {
        if stage != request.stage {
            stage = request.stage
        }
        if curfew != request.curfew {
            curfew = request.curfew
        }
        if pinnedNow != request.pinnedNow {
            pinnedNow = request.pinnedNow
        }
        if voice != request.voice {
            voice = request.voice
        }
        if palette != request.palette {
            palette = request.palette
        }
        if actions != request.actions {
            actions = request.actions
        }
        if holdDuration != request.holdDuration {
            holdDuration = request.holdDuration
        }
    }
}
