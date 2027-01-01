import CurfewAtmosphere
import CurfewKit
import Observation
import SwiftUI

/// Which warnings show the notice. The thirty and fifteen minute notices can
/// be dismissed without silencing the next stage; the last five minutes stay.
struct WarningNoticeVisibility: Equatable {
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
    /// Whole seconds to curfew for the tick, the chime and the overlay.
    /// `minutesRemaining` is `Int.max` while idle or locked, and multiplying
    /// it by 60 traps, so both inputs are clamped to a day first.
    static func secondsRemaining(
        lockDate: Date?,
        minutesRemaining: Int,
        now: Date
    ) -> Int {
        if let lockDate {
            let interval = min(max(0, lockDate.timeIntervalSince(now).rounded(.up)), 86400)
            return Int(interval)
        }
        return min(max(0, minutesRemaining), 1440) * 60
    }

    /// The time to curfew: whole minutes, rounded up, until the final
    /// minute, then minutes and seconds. A seconds count ticking in the
    /// corner of the screen for half an hour pulls the eye every second.
    static func countdown(secondsRemaining: Int) -> String {
        let seconds = max(0, secondsRemaining)
        guard seconds > 60 else {
            return String(format: "%d:%02d", seconds / 60, seconds % 60)
        }
        let minutes = (seconds + 59) / 60
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.minutes], width: .abbreviated))
    }

    /// The word beside the countdown: "30 min left", "0:42 left". The
    /// sunset symbol already says what it counts to.
    static let countdownLabel = String(
        localized: "left",
        comment: "Short unit suffix beside warning notice countdown."
    )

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

/// How far night has come over the last five minutes: 0 until then, 1 at
/// curfew. Everything that warns by color or darkness reads this one value,
/// so nothing changes in a step at a warning stage.
enum WarningDusk {
    static let span: TimeInterval = 5 * 60

    /// Eased in, so the change is slow at first and gathers toward the lock.
    static func progress(secondsRemaining: TimeInterval) -> Double {
        let linear = 1 - min(max(secondsRemaining / span, 0), 1)
        return linear * linear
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
