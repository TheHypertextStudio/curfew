import CurfewKit
import Observation
import SwiftUI

/// How dark the screen gets as curfew nears. Night closes in from the
/// edges and leaves the middle, where the work is, readable until the lock.
/// Neutral black, so the screen never takes on a color cast; the notice
/// carries the warmth.
enum WarningDim {
    static func edgeOpacity(dusk: Double) -> Double {
        0.6 * dusk
    }

    static func centerOpacity(dusk: Double) -> Double {
        0.15 * dusk
    }

    /// Under Reduce Transparency one flat dim replaces the gradient, a step
    /// darker than its edges so the warning stays as plain.
    static func flatOpacity(dusk: Double) -> Double {
        0.65 * dusk
    }
}

/// Observable state driving ``ImmersiveWarningOverlayView`` across every
/// connected display. The windows are built once; a tick changes these
/// values in place.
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

    /// When the current shimmer stage was entered. Windows are made per
    /// Space as the person visits them, and a window made after the shimmer
    /// has played must not play it again.
    @ObservationIgnored var entryStartedAt: Date?

    /// Whether a window appearing at `date` still belongs to the stage's
    /// entry and should play the shimmer.
    func isFreshEntry(at date: Date) -> Bool {
        guard let entryStartedAt else { return false }
        return date.timeIntervalSince(entryStartedAt) < 2
    }

    /// The curfew the dim darkens toward; nil draws no dim.
    var curfew: Date?

    /// The demo fixture's fixed clock; nil follows the wall clock.
    var pinnedNow: Date?

    /// How far dusk has come at `date`, read every second by the view so the
    /// dim deepens continuously rather than at each stage.
    func dusk(at date: Date) -> Double {
        guard let curfew else { return 0 }
        let now = pinnedNow ?? date
        return WarningDusk.progress(secondsRemaining: curfew.timeIntervalSince(now))
    }
}

/// Pure presentation rules for ``ImmersiveWarningOverlayView`` governing
/// Reduce Motion and Reduce Transparency behavior.
enum ImmersiveWarningOverlayPolicy {
    /// Whether the overlay windows have anything to draw: the dusk dim from
    /// T-5, the entry shimmer at T-30 and T-15, or the final-minute border.
    /// The lock replaces the overlay, so it draws nothing there.
    static func isVisible(stage: WarningStage) -> Bool {
        guard stage != .lockout else { return false }
        return stage.overlayOpacity > 0 || stage.showsEntryShimmer || stage.showsFinalBorder
    }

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
/// The backdrop is one continuous dusk over the last five minutes, darker at
/// the edges than over the work. On top sit the entry shimmer at T-30 and
/// T-15 and the perimeter border of the final minute, which pulses in the
/// last ten seconds. Neutral black and warm white keep active work free of
/// a color cast. Reduce Transparency swaps the gradient for a flat dim and a
/// crisp outline; Reduce Motion drops the shimmer and holds the border still.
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
                    .transition(.opacity)
            }
            if state.stage.showsFinalBorder {
                finalBorderLayer
                    .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: state.stage.showsFinalBorder
        )
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .task(id: state.entryGeneration) {
            triggerEntryShimmerIfNeeded()
        }
        .task(id: isPulsingFinalBorder) {
            updateFinalBorderPulse()
        }
    }

    /// Reads the time every second and eases between readings, so the
    /// screen darkens continuously instead of in steps at each stage.
    private var backdropLayer: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let dusk = state.dusk(at: context.date)
            ZStack {
                dim
                if reduceTransparency, !state.stage.showsFinalBorder {
                    Rectangle()
                        .inset(by: 1)
                        .strokeBorder(SundownPalette.warmWhite.opacity(0.65), lineWidth: 1.5)
                }
            }
            .opacity(dusk)
            .animation(
                CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
                value: dusk
            )
        }
    }

    /// Drawn once at full dusk and faded as a whole: both stops scale with
    /// dusk, so one opacity keeps their ratio and costs only compositing.
    @ViewBuilder
    private var dim: some View {
        if reduceTransparency {
            Color.black.opacity(WarningDim.flatOpacity(dusk: 1))
        } else {
            EllipticalGradient(
                colors: [
                    .black.opacity(WarningDim.centerOpacity(dusk: 1)),
                    .black.opacity(WarningDim.edgeOpacity(dusk: 1))
                ],
                center: .center, startRadiusFraction: 0.15, endRadiusFraction: 0.75
            )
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
        ), state.isFreshEntry(at: Date()) else {
            shimmerOpacity = 0
            return
        }
        shimmerOpacity = 1
        withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion)) {
            shimmerOpacity = 0
        }
    }

    private func updateFinalBorderPulse() {
        guard isPulsingFinalBorder else {
            withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)) {
                pulsePhase = false
            }
            return
        }
        pulsePhase = false
        withAnimation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion)
                .repeatForever(autoreverses: true)
        ) {
            pulsePhase = true
        }
    }
}
