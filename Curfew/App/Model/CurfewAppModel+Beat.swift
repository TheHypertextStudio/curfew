import CurfewKit
import Foundation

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
        inputs.hasEveningDraft = !reflectionState.eveningDraft.values.isEmpty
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
        if state.phase == .warning {
            inputs.secondsRemaining = WarningNoticeContent.secondsRemaining(
                lockDate: state.lockDate, minutesRemaining: state.minutesRemaining,
                now: currentTime
            )
            inputs.noticeRequest = warningNoticeRequest
        }
        return inputs
    }
}
