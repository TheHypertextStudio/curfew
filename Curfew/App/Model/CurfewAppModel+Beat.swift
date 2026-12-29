import CurfewKit
import Foundation
import Observation

/// What the stage remembers about the dusk notice between ticks: which early
/// notice the person closed or let step aside, and which curfew's countdown
/// already ran out. Both feed the beat, so a dismissal takes the notice down
/// through the same render as everything else.
@Observable
@MainActor
final class CurfewStageRuntime {
    var noticeDismissal = WarningNoticeVisibility()
    var expiredNoticeCurfew: Date?
}

extension CurfewAppModel {
    /// Where the day's script stands right now. Everything Curfew draws over
    /// the desktop follows this one value.
    var beat: CurfewBeat {
        CurfewBeatResolver.resolve(beatInputs)
    }

    var beatInputs: BeatInputs {
        var inputs = BeatInputs(now: currentTime)
        inputs.phase = state.phase
        inputs.warningStage = state.warningStage
        inputs.upcomingCurfew = upcomingCurfew
        inputs.presentsEnforcement = isEnforcementRunning || isDemoSession
        inputs.isEnforcingLockout = isEnforcingLockout
        inputs.isDaybreakPresented = reflectionState.isDaybreakPresented
        inputs.isEveningReflectionPending = reflectionState.isEveningReflectionPending
        inputs.hasEveningDraft = reflectionState.eveningDraft.hasMeaningfulContent
        inputs.isTemporaryRestRelease = isTemporaryRestRelease
        inputs.isOverrideComposerVisible = isOverrideComposerVisible && isEnforcingLockout
        inputs.isHandoffAmbient = restHandoffIsAmbient
        inputs.restriction = restRestrictionStatus
        inputs.leadMinutes = restAppearance.sunriseLeadMinutes
        let pages = sunriseRuntime.pages
        inputs.sunrise = SunriseBeat(
            pageIndex: sunriseRuntime.pageIndex, pageCount: pages.count,
            lastNightNote: pages.lazy.compactMap(\.note).first
        )
        inputs.noticeDismissal = stageRuntime.noticeDismissal
        inputs.expiredNoticeCurfew = stageRuntime.expiredNoticeCurfew
        if state.phase == .warning {
            inputs.secondsRemaining = WarningNoticeContent.secondsRemaining(
                lockDate: state.lockDate, minutesRemaining: state.minutesRemaining,
                now: currentTime
            )
            inputs.noticeRequest = warningNoticeRequest
        }
        return inputs
    }

    /// The person closed the notice, or an early one stepped aside. The
    /// last five minutes cannot be dismissed.
    func dismissWarningNotice(_ stage: WarningStage) {
        guard WarningNoticeVisibility.isDismissible(stage) else { return }
        stageRuntime.noticeDismissal.dismiss(stage)
    }

    /// The countdown to `curfew` ran out; its late ticks must not show it again.
    func expireWarningNotice(curfew: Date) {
        stageRuntime.expiredNoticeCurfew = curfew
    }

    /// Dusk is over, so the next one starts with every notice due again.
    func resetWarningNotice() {
        if stageRuntime.noticeDismissal != WarningNoticeVisibility() {
            stageRuntime.noticeDismissal.reset()
        }
        if stageRuntime.expiredNoticeCurfew != nil {
            stageRuntime.expiredNoticeCurfew = nil
        }
    }
}
