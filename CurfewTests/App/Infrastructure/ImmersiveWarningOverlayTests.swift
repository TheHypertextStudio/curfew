@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct ImmersiveWarningOverlayTests {
    private static let orderedStages: [WarningStage] = [
        .none,
        .thirtyMinutes,
        .fifteenMinutes,
        .fiveMinutes,
        .twoMinutes,
        .oneMinute,
        .lockout
    ]

    @Test("Existing WarningStage overlayOpacity values remain unchanged")
    func overlayOpacityValuesRemainUnchanged() {
        #expect(WarningStage.none.overlayOpacity == 0)
        #expect(WarningStage.thirtyMinutes.overlayOpacity == 0)
        #expect(WarningStage.fifteenMinutes.overlayOpacity == 0)
        #expect(WarningStage.fiveMinutes.overlayOpacity == 0.10)
        #expect(WarningStage.twoMinutes.overlayOpacity == 0.25)
        #expect(WarningStage.oneMinute.overlayOpacity == 0.40)
        #expect(WarningStage.lockout.overlayOpacity == 1.0)
    }

    @Test("Entry shimmer is enabled only for T-30 and T-15 stages")
    func entryShimmerStageEligibility() {
        #expect(!WarningStage.none.showsEntryShimmer)
        #expect(WarningStage.thirtyMinutes.showsEntryShimmer)
        #expect(WarningStage.fifteenMinutes.showsEntryShimmer)
        #expect(!WarningStage.fiveMinutes.showsEntryShimmer)
        #expect(!WarningStage.twoMinutes.showsEntryShimmer)
        #expect(!WarningStage.oneMinute.showsEntryShimmer)
        #expect(!WarningStage.lockout.showsEntryShimmer)
    }

    @Test("Overlay windows show while the dim, the shimmer or the border has something to draw")
    func overlayVisibility() {
        #expect(!ImmersiveWarningOverlayPolicy.isVisible(stage: .none))
        #expect(ImmersiveWarningOverlayPolicy.isVisible(stage: .thirtyMinutes))
        #expect(ImmersiveWarningOverlayPolicy.isVisible(stage: .fifteenMinutes))
        #expect(ImmersiveWarningOverlayPolicy.isVisible(stage: .fiveMinutes))
        #expect(ImmersiveWarningOverlayPolicy.isVisible(stage: .oneMinute))
        #expect(!ImmersiveWarningOverlayPolicy.isVisible(stage: .lockout))
    }

    @Test("A window made on another Space after the stage began does not replay the shimmer")
    @MainActor
    func shimmerPlaysOnlyOnStageEntry() {
        let entered = Date(timeIntervalSince1970: 1_800_000_000)
        let state = WarningOverlayState()
        #expect(!state.isFreshEntry(at: entered))
        state.entryStartedAt = entered
        #expect(state.isFreshEntry(at: entered.addingTimeInterval(0.5)))
        #expect(!state.isFreshEntry(at: entered.addingTimeInterval(30)))
    }

    @Test("Overlay dusk follows the curfew continuously and honors a pinned demo clock")
    @MainActor
    func overlayDuskIsContinuous() {
        let curfew = Date(timeIntervalSince1970: 1_800_000_000)
        let state = WarningOverlayState()
        #expect(state.dusk(at: curfew) == 0)

        state.curfew = curfew
        #expect(state.dusk(at: curfew.addingTimeInterval(-600)) == 0)
        let earlier = state.dusk(at: curfew.addingTimeInterval(-200))
        let later = state.dusk(at: curfew.addingTimeInterval(-199))
        #expect(earlier > 0 && earlier < later)
        #expect(state.dusk(at: curfew) == 1)

        state.pinnedNow = curfew.addingTimeInterval(-150)
        #expect(state.dusk(at: curfew) == WarningDusk.progress(secondsRemaining: 150))
    }

    @Test("Final perimeter border is active only during the one-minute stage")
    func finalBorderStageEligibility() {
        #expect(!WarningStage.none.showsFinalBorder)
        #expect(!WarningStage.thirtyMinutes.showsFinalBorder)
        #expect(!WarningStage.fifteenMinutes.showsFinalBorder)
        #expect(!WarningStage.fiveMinutes.showsFinalBorder)
        #expect(!WarningStage.twoMinutes.showsFinalBorder)
        #expect(WarningStage.oneMinute.showsFinalBorder)
        #expect(!WarningStage.lockout.showsFinalBorder)
    }

    @Test("Entry shimmer animates only on T-30 and T-15 when Reduce Motion is off")
    func entryShimmerAnimationPolicy() {
        for stage in Self.orderedStages {
            let expected = stage == .thirtyMinutes || stage == .fifteenMinutes
            #expect(
                ImmersiveWarningOverlayPolicy.shouldAnimateEntryShimmer(
                    stage: stage,
                    reduceMotion: false
                ) == expected
            )
            #expect(
                !ImmersiveWarningOverlayPolicy.shouldAnimateEntryShimmer(
                    stage: stage,
                    reduceMotion: true
                )
            )
        }
    }

    @Test("Final border pulses only during final 10 seconds of T-1 when Reduce Motion is off")
    func finalBorderPulsePolicy() {
        for stage in Self.orderedStages where stage != .oneMinute {
            #expect(
                !ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                    stage: stage,
                    secondsRemaining: 5,
                    reduceMotion: false
                )
            )
        }

        #expect(
            !ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                stage: .oneMinute,
                secondsRemaining: 0,
                reduceMotion: false
            )
        )
        #expect(
            !ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                stage: .oneMinute,
                secondsRemaining: 11,
                reduceMotion: false
            )
        )
        #expect(
            ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                stage: .oneMinute,
                secondsRemaining: 10,
                reduceMotion: false
            )
        )
        #expect(
            ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                stage: .oneMinute,
                secondsRemaining: 1,
                reduceMotion: false
            )
        )
        #expect(
            !ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
                stage: .oneMinute,
                secondsRemaining: 5,
                reduceMotion: true
            )
        )
    }

    @Test("Final border opacity stays steady when Reduce Motion is on or >10s remain")
    func finalBorderOpacitySteadyCases() {
        let steady = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 30,
            pulsePhase: false,
            reduceMotion: false,
            reduceTransparency: false
        )
        let steadyPhaseTrue = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 30,
            pulsePhase: true,
            reduceMotion: false,
            reduceTransparency: false
        )
        #expect(steady > 0)
        #expect(steady == steadyPhaseTrue)

        let reducedMotionLow = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 5,
            pulsePhase: false,
            reduceMotion: true,
            reduceTransparency: false
        )
        let reducedMotionHigh = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 5,
            pulsePhase: true,
            reduceMotion: true,
            reduceTransparency: false
        )
        #expect(reducedMotionLow > 0)
        #expect(reducedMotionLow == reducedMotionHigh)
    }

    @Test("Final border opacity pulses within bounds and increases under Reduce Transparency")
    func finalBorderOpacityPulsingAndReduceTransparency() {
        let pulseLow = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 5,
            pulsePhase: false,
            reduceMotion: false,
            reduceTransparency: false
        )
        let pulseHigh = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 5,
            pulsePhase: true,
            reduceMotion: false,
            reduceTransparency: false
        )
        #expect(pulseLow > 0 && pulseLow <= 1.0)
        #expect(pulseHigh > 0 && pulseHigh <= 1.0)
        #expect(pulseLow != pulseHigh)

        let highContrast = ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: 30,
            pulsePhase: false,
            reduceMotion: false,
            reduceTransparency: true
        )
        #expect(highContrast >= 0.8)
    }
}
