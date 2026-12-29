import CurfewAtmosphere
import CurfewKit
import Foundation

/// Where the day's script stands, as the one value everything Curfew puts
/// over the desktop is drawn from. ``CurfewStage`` renders exactly this beat
/// and nothing else, so what is on screen can never disagree with it.
///
/// The script runs work (``offstage``), dusk, curfew (with the evening
/// reflection inside it), night, the Sunrise gate, then work again. An evening
/// close-out left unfinished at unlock carries over into the morning as its
/// own covering beat, and the screen saver handoff is a mode of the night.
enum CurfewBeat: Equatable {
    /// Nothing over the desktop.
    case offstage
    /// The last half hour: the click-through dim and the corner notice.
    case dusk(DuskBeat)
    /// The enforced lock, with at most one panel on it.
    case curfew(CurfewNight)
    /// The morning gate the person completes before the day starts.
    case sunrise(SunriseBeat)
    /// Last night's unfinished close-out, carried past the unlock.
    case evening(EveningCarryover)
    /// The screen saver owns the display over a curfew beat.
    indirect case ambient(CurfewBeat)

    /// Which scene this beat belongs to, ignoring the handoff.
    var scene: CurfewBeat {
        if case .ambient(let underlying) = self {
            return underlying.scene
        }
        return self
    }

    var isAmbient: Bool {
        if case .ambient = self {
            return true
        }
        return false
    }

    var isDusk: Bool {
        if case .dusk = self {
            return true
        }
        return false
    }

    var isCurfew: Bool {
        if case .curfew = self {
            return true
        }
        return false
    }

    var isSunrise: Bool {
        if case .sunrise = self {
            return true
        }
        return false
    }

    var isEvening: Bool {
        if case .evening = self {
            return true
        }
        return false
    }

    /// What the log calls this beat. It names the scene and the gate's page,
    /// never a question or an answer.
    var logName: String {
        switch self {
        case .offstage: "nothing"
        case .dusk: "dusk"
        case .curfew: "curfew"
        case .sunrise(let sunrise): "sunrise page \(sunrise.pageIndex + 1) of \(sunrise.pageCount)"
        case .evening: "evening carry-over"
        case .ambient: "screen saver"
        }
    }

    /// Whether the beat covers every display and takes the person's input.
    var isCovering: Bool {
        windowMode == .covering
    }

    var windowMode: StageWindowMode {
        StageWindowMode(self)
    }

    /// The panel on a covering beat.
    var panel: BeatPanel {
        switch scene {
        case .curfew(let night): night.panel
        case .evening: .eveningReflection
        default: .none
        }
    }

    /// The dusk notice, when one shows.
    var notice: WarningNoticeRequest? {
        if case .dusk(let dusk) = self {
            return dusk.notice
        }
        return nil
    }

    /// The covering scene's content, for the rest screen's choreography.
    var restContent: RestContentState {
        switch scene {
        case .sunrise: .morning
        case .curfew(let night) where night.holdsEvening: .evening
        case .evening: .evening
        default: .quiet
        }
    }
}

/// How a beat uses the stage's windows.
enum StageWindowMode: Equatable {
    /// No stage window on screen.
    case hidden
    /// Click-through dim with the interactive notice beside it.
    case passThrough
    /// Opaque on every display, holding keyboard and mouse.
    case covering

    init(_ beat: CurfewBeat) {
        switch beat.scene {
        case .offstage: self = .hidden
        case .dusk: self = .passThrough
        case .curfew, .sunrise, .evening, .ambient: self = .covering
        }
    }
}

/// The one panel a covering beat may show.
enum BeatPanel: Equatable {
    case none
    case overrideComposer
    case eveningReflection
}

struct DuskBeat: Equatable {
    var stage: WarningStage
    /// The curfew the dim darkens toward; nil draws no dim.
    var curfew: Date?
    var secondsRemaining: Int
    /// Whether the dim, shimmer or final border has anything to draw.
    var showsBackdrop: Bool
    /// The corner notice; nil while it is dismissed, expired or not due.
    var notice: WarningNoticeRequest?
}

struct CurfewNight: Equatable {
    var restriction: RestRestrictionStatus
    /// Minutes before the unlock that the lock starts leading into morning.
    var leadMinutes: Int
    var panel: BeatPanel
    /// The evening close-out is open, even while the composer covers it.
    var holdsEvening = false
}

struct SunriseBeat: Equatable {
    var pageIndex: Int
    var pageCount: Int
    var lastNightNote: String?
}

struct EveningCarryover: Equatable {
    var restriction: RestRestrictionStatus
}

/// Every raw fact a beat is built from. Only ``CurfewBeatResolver`` reads
/// them; views and windows read the beat.
struct BeatInputs: Equatable {
    var now: Date
    var phase: EnforcementPhase = .working
    var warningStage: WarningStage = .none
    var secondsRemaining = 0
    var upcomingCurfew: Date?
    /// Armed enforcement, or a demo standing in for it.
    var presentsEnforcement = true
    /// Locked, and this build is the enforcer rather than standing by.
    var isEnforcingLockout = false
    var isDaybreakPresented = false
    var isEveningReflectionPending = false
    var hasEveningDraft = false
    var isTemporaryRestRelease = false
    var isOverrideComposerVisible = false
    var isHandoffAmbient = false
    var restriction: RestRestrictionStatus = .released
    var leadMinutes = 0
    var sunrise = SunriseBeat(pageIndex: 0, pageCount: 0, lastNightNote: nil)
    /// What the notice would say this second, if it shows.
    var noticeRequest: WarningNoticeRequest?
    var noticeDismissal = WarningNoticeVisibility()
    /// The curfew whose notice already left at zero.
    var expiredNoticeCurfew: Date?
}

/// The precedence between the day's beats, kept in one place. The enforced
/// night wins over everything; an unfinished evening carries over ahead of
/// Sunrise so last night's note resolves before the morning page loads; dusk
/// shows only while armed enforcement counts down.
enum CurfewBeatResolver {
    static func resolve(_ inputs: BeatInputs) -> CurfewBeat {
        if inputs.presentsEnforcement, inputs.isEnforcingLockout {
            let night = CurfewBeat.curfew(CurfewNight(
                restriction: inputs.restriction, leadMinutes: inputs.leadMinutes,
                panel: nightPanel(inputs), holdsEvening: inputs.isEveningReflectionPending
            ))
            return inputs.isHandoffAmbient ? .ambient(night) : night
        }
        if isCarryingEvening(inputs) {
            return .evening(EveningCarryover(restriction: inputs.restriction))
        }
        if inputs.isDaybreakPresented, inputs.phase == .working {
            return .sunrise(inputs.sunrise)
        }
        if inputs.presentsEnforcement, inputs.phase == .warning {
            let dusk = DuskBeat(
                stage: inputs.warningStage, curfew: inputs.upcomingCurfew,
                secondsRemaining: inputs.secondsRemaining,
                showsBackdrop: ImmersiveWarningOverlayPolicy.isVisible(stage: inputs.warningStage),
                notice: notice(inputs)
            )
            if dusk.showsBackdrop || dusk.notice != nil {
                return .dusk(dusk)
            }
        }
        return .offstage
    }

    private static func nightPanel(_ inputs: BeatInputs) -> BeatPanel {
        if inputs.isOverrideComposerVisible {
            return .overrideComposer
        }
        return inputs.isEveningReflectionPending ? .eveningReflection : .none
    }

    /// Last night's close-out keeps its draft past the unlock, until an
    /// override hands the evening back.
    private static func isCarryingEvening(_ inputs: BeatInputs) -> Bool {
        inputs.isEveningReflectionPending && inputs.hasEveningDraft
            && (inputs.phase == .working || inputs.phase == .dayOff)
            && !inputs.isTemporaryRestRelease
    }

    private static func notice(_ inputs: BeatInputs) -> WarningNoticeRequest? {
        guard inputs.noticeDismissal.shouldShow(inputs.warningStage),
              WarningNoticeLifetime.isLive(curfew: inputs.upcomingCurfew, now: inputs.now),
              inputs.upcomingCurfew != inputs.expiredNoticeCurfew
        else { return nil }
        var request = inputs.noticeRequest ?? WarningNoticeRequest(
            stage: inputs.warningStage, curfew: inputs.upcomingCurfew, actions: nil,
            holdDuration: 2, voice: .standard, palette: .standard, pinnedNow: nil
        )
        request.stage = inputs.warningStage
        request.curfew = inputs.upcomingCurfew
        return request
    }
}
