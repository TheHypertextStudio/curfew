import SwiftUI

/// Codified motion tokens for Curfew's Horizon surfaces.
///
/// Every transition in Today, Lockout, Sunrise, and the overlays resolves
/// through ``animation(_:reduceMotion:)`` so Reduce Motion always replaces
/// spatial movement and scaling with a crisp 0.15 s opacity crossfade rather
/// than snapping abruptly or triggering vestibular motion.
enum CurfewMotion: String, CaseIterable, Sendable {
    /// Clock repositioning and scale changes between quiet and compact states.
    case clockMorph
    /// Evening close-out and override composer panel entry/exit.
    case panelReveal
    /// Cross-scene transition between Lockout, Sunrise, and Ambient saver.
    case sceneTransition
    /// Advancing between Sunrise pages.
    case pageAdvance
    /// Hover lifts, toggle ticks, and inline edit reveals.
    case microFeedback
    /// Interpolating `HorizonHush` behind text as scenes change.
    case hushFade

    /// Duration in seconds when motion is active.
    var activeDuration: Double {
        switch self {
        case .clockMorph: 0.55
        case .panelReveal: 0.42
        case .sceneTransition: 0.45
        case .pageAdvance: 0.32
        case .microFeedback: 0.18
        case .hushFade: 0.40
        }
    }

    /// Fixed duration used under Reduce Motion for gentle opacity transitions.
    static let reducedDuration: Double = 0.15

    /// The resolved SwiftUI `Animation` for this token.
    static func animation(_ token: CurfewMotion, reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: reducedDuration)
        }
        return switch token {
        case .clockMorph:
            .spring(response: 0.55, dampingFraction: 0.86)
        case .panelReveal:
            .spring(response: 0.42, dampingFraction: 0.88)
        case .sceneTransition:
            .smooth(duration: token.activeDuration)
        case .pageAdvance:
            .spring(response: 0.32, dampingFraction: 0.90)
        case .microFeedback:
            .snappy(duration: token.activeDuration)
        case .hushFade:
            .easeInOut(duration: token.activeDuration)
        }
    }

    /// The resolved transition for content swapping inside a scene.
    static func contentTransition(
        reduceMotion: Bool, offsetY: CGFloat = 12
    ) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .opacity.combined(with: .offset(y: offsetY))
    }
}
