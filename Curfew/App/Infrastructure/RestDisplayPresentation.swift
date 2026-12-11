import Observation

/// Per-display rendering state. A cover stays opaque while its display is
/// dark; the view consumes each reveal generation exactly once.
@Observable
final class RestDisplayPresentation {
    var isVisible = false
    var revealGeneration = 0
}
