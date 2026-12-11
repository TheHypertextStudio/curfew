import Observation

/// What one covering window's view needs from the stage: whether its display
/// is awake, so the scene shows instead of the black cover, and a counter the
/// stage bumps each time the display comes back from dark, so the view plays
/// the arrival again. Input never depends on either value.
@Observable
final class DisplayReveal {
    var isVisible = false
    var revealGeneration = 0
}
