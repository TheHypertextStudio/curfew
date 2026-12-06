import CurfewKit
import Foundation

extension CurfewAppModel {
    /// What the floating notice shows this tick. It counts to the curfew the
    /// person will meet: during an override that re-locks, that is the
    /// override's end, not the schedule's lock time that already passed.
    var warningNoticeRequest: WarningNoticeRequest {
        WarningNoticeRequest(
            stage: state.warningStage,
            curfew: upcomingCurfew,
            actions: WarningNoticeContent.actions(
                for: state.warningStage,
                presentation: TodayPresentation.resolve(noticeSituation, voice: voice)
            ),
            holdDuration: Self.extensionConfirmationHoldSeconds,
            voice: voice,
            palette: horizonPalette,
            pinnedNow: isDemoSession ? currentTime : nil
        )
    }

    /// The demo fixture never arms enforcement, so it would offer nothing.
    /// It shows what an armed Curfew offers, and the overlay binds the
    /// buttons to nothing there.
    private var noticeSituation: TodaySituation {
        var situation = todaySituation
        if isDemoSession, state.phase == .warning {
            situation.enforcing = true
            situation.canCallItADay = true
        }
        return situation
    }
}
