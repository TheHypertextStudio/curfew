import CurfewAtmosphere
import CurfewKit
import Observation
import SwiftUI

/// The beat the stage's covering windows draw. It follows the stage's
/// render while a covering beat is on screen and holds the last one while the
/// windows fade to the desktop, so a departing scene never redraws as a
/// different scene on its way out.
@Observable
@MainActor
final class StagePresentation {
    var beat: CurfewBeat = .offstage
}

extension EnvironmentValues {
    /// The covering beat a lock region draws. Nil outside the stage, where a
    /// region falls back to the model's own beat.
    @Entry var curfewBeat: CurfewBeat?
}

/// The one root every stage window hosts. A stage window shows one layer of
/// the day's script, and each layer is built from the same regions: the sky,
/// the clock, the words, the panel and the ground.
///
/// - The backdrop is the dusk sky over the desktop: the dim that deepens over
///   the last five minutes, the shimmer and the final border.
/// - The notice is the dusk panel in the corner.
/// - The scene is the covering sky with the night's clock, words, panel and
///   ground, or the Sunrise gate's pages.
struct CurfewStageView: View {
    enum Layer {
        case backdrop(WarningOverlayState)
        case notice(WarningNoticeState)
        case scene(
            model: CurfewAppModel, display: RestDisplayPresentation, scene: LockScene,
            presentation: StagePresentation
        )
    }

    let layer: Layer

    var body: some View {
        switch layer {
        case .backdrop(let state):
            ImmersiveWarningOverlayView(state: state)
        case .notice(let state):
            WarningNoticeView(state: state)
        case .scene(let model, let display, let scene, let presentation):
            RestScreenView(model: model, display: display, scene: scene, stage: presentation)
                .curfewTheme(model)
        }
    }
}
