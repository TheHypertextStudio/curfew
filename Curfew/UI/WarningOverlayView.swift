import CurfewKit
import Observation
import SwiftUI

/// Observable state driving ``ImmersiveWarningOverlayView`` across every
/// connected display. The hosting window stays mounted while ticks update
/// `stage`, `secondsRemaining`, and `entryGeneration` in place.
@Observable
@MainActor
final class WarningOverlayState {
    /// Current warning escalation stage.
    var stage: WarningStage = .none

    /// Whole seconds remaining until curfew, used to engage the final-10 s
    /// perimeter border pulse during ``WarningStage/oneMinute``.
    var secondsRemaining = 0

    /// Monotonic counter bumped each time an early warning stage is entered so
    /// the top-edge entry shimmer replays once per stage entry.
    var entryGeneration = 0
}

/// Pure presentation rules for ``ImmersiveWarningOverlayView`` governing
/// Reduce Motion and Reduce Transparency behavior.
enum ImmersiveWarningOverlayPolicy {
    /// Returns `true` when the top-edge entry shimmer should animate for
    /// `stage` under the current `reduceMotion` setting.
    static func shouldAnimateEntryShimmer(stage: WarningStage, reduceMotion: Bool) -> Bool {
        stage.showsEntryShimmer && !reduceMotion
    }

    /// Returns `true` when the final-minute perimeter border should breathe
    /// (last 10 seconds of `T-1` with Reduce Motion disabled).
    static func shouldPulseFinalBorder(
        stage: WarningStage,
        secondsRemaining: Int,
        reduceMotion: Bool
    ) -> Bool {
        stage == .oneMinute && (1 ... 10).contains(secondsRemaining) && !reduceMotion
    }

    /// Opacity applied to the final-minute perimeter border stroke.
    ///
    /// Stays steady whenever `reduceMotion` is enabled or more than 10 seconds
    /// remain, alternates between two bounded levels across `pulsePhase` during
    /// the final 10 seconds, and stays at high solid contrast (`>= 0.8`) when
    /// `reduceTransparency` is enabled.
    static func finalBorderOpacity(
        secondsRemaining: Int,
        pulsePhase: Bool,
        reduceMotion: Bool,
        reduceTransparency: Bool
    ) -> Double {
        let isPulsing = shouldPulseFinalBorder(
            stage: .oneMinute,
            secondsRemaining: secondsRemaining,
            reduceMotion: reduceMotion
        )
        if reduceTransparency {
            if isPulsing {
                return pulsePhase ? 0.96 : 0.82
            }
            return 0.88
        }
        if isPulsing {
            return pulsePhase ? 0.72 : 0.28
        }
        return 0.45
    }
}

/// Full-screen, click-through peripheral warning overlay rendered across each
/// display during the warning phase.
///
/// Uses neutral black washes and soft-white edges rather than warm or amber
/// tints so active work never acquires a color cast. Respects both
/// `accessibilityReduceTransparency` (solid bumped dim plus crisp border)
/// and `accessibilityReduceMotion` (no entry shimmer, static final border).
struct ImmersiveWarningOverlayView: View {
    /// Shared observable state updated on each engine tick.
    let state: WarningOverlayState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var shimmerOpacity = 0.0
    @State private var pulsePhase = false

    private var isPulsingFinalBorder: Bool {
        ImmersiveWarningOverlayPolicy.shouldPulseFinalBorder(
            stage: state.stage,
            secondsRemaining: state.secondsRemaining,
            reduceMotion: reduceMotion
        )
    }

    private var borderOpacity: Double {
        ImmersiveWarningOverlayPolicy.finalBorderOpacity(
            secondsRemaining: state.secondsRemaining,
            pulsePhase: pulsePhase,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        ZStack {
            backdropLayer
            if ImmersiveWarningOverlayPolicy.shouldAnimateEntryShimmer(
                stage: state.stage,
                reduceMotion: reduceMotion
            ) {
                entryShimmerLayer
            }
            if state.stage.showsFinalBorder {
                finalBorderLayer
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .task(id: state.entryGeneration) {
            triggerEntryShimmerIfNeeded()
        }
        .task(id: isPulsingFinalBorder) {
            updateFinalBorderPulse()
        }
    }

    @ViewBuilder
    private var backdropLayer: some View {
        if reduceTransparency {
            if state.stage.overlayOpacity > 0 {
                OverlayCoordinator.warningDim(
                    opacity: state.stage.overlayOpacity,
                    reduceTransparency: true
                )
                if !state.stage.showsFinalBorder {
                    Rectangle()
                        .inset(by: 1)
                        .strokeBorder(SundownPalette.warmWhite.opacity(0.65), lineWidth: 1.5)
                }
            }
        } else if state.stage.vignetteEdgeOpacity > 0 {
            GeometryReader { proxy in
                let diagonal = hypot(proxy.size.width, proxy.size.height)
                RadialGradient(
                    colors: [
                        Color.black.opacity(state.stage.vignetteCenterOpacity),
                        Color.black.opacity(state.stage.vignetteEdgeOpacity)
                    ],
                    center: .center,
                    startRadius: 120,
                    endRadius: max(160, diagonal * 0.55)
                )
            }
        }
    }

    private var entryShimmerLayer: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [
                    Color.white.opacity(0.5),
                    Color.white.opacity(0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 6)
            .opacity(shimmerOpacity)
            Spacer()
        }
    }

    private var finalBorderLayer: some View {
        Rectangle()
            .inset(by: 2)
            .strokeBorder(SundownPalette.warmWhite, lineWidth: 2)
            .opacity(borderOpacity)
    }

    private func triggerEntryShimmerIfNeeded() {
        guard ImmersiveWarningOverlayPolicy.shouldAnimateEntryShimmer(
            stage: state.stage,
            reduceMotion: reduceMotion
        ) else {
            shimmerOpacity = 0
            return
        }
        shimmerOpacity = 1
        withAnimation(.easeOut(duration: 2.0)) {
            shimmerOpacity = 0
        }
    }

    private func updateFinalBorderPulse() {
        guard isPulsingFinalBorder else {
            withAnimation(.default) {
                pulsePhase = false
            }
            return
        }
        pulsePhase = false
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
            pulsePhase = true
        }
    }
}
