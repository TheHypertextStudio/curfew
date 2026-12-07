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

/// The curfew the dim darkens toward, observed by windows built once.
@Observable
@MainActor
final class WarningTintState {
    var curfew: Date?
    /// The demo fixture's fixed clock; nil follows the wall clock.
    var pinnedNow: Date?
}

/// The warning phase's screen dim. It reads the time left every second and
/// eases between readings, so the screen darkens continuously instead of in
/// steps at each warning stage.
struct WarningDimView: View {
    let tint: WarningTintState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = tint.pinnedNow ?? context.date
            let dusk = tint.curfew.map {
                WarningDusk.progress(secondsRemaining: $0.timeIntervalSince(now))
            } ?? 0
            dim
                .opacity(dusk)
                .animation(.linear(duration: 1), value: dusk)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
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
}
