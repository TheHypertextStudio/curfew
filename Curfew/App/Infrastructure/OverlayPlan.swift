import CurfewKit

/// The one thing Curfew presents right now. ``OverlayCoordinator`` renders
/// exactly this value each tick and tears down everything else, so no two
/// surfaces can stack up from independent flags.
///
/// Only ``Surface/lockout`` covers the screen and takes input, and only while
/// this build is enforcing a lockout. Reflection is never an overlay: Sunrise
/// and an evening close-out carried past unlock open in an ordinary window,
/// and during the lockout the evening close-out is content of the lock itself.
struct OverlayPlan: Equatable {
    enum Surface: Equatable {
        case none
        /// The click-through warning dim and its notice.
        case warning(WarningStage)
        /// The covering, input-capturing lock.
        case lockout
    }

    enum ReflectionWindow: Equatable {
        case morning
        case evening
    }

    var surface: Surface
    var reflectionWindow: ReflectionWindow?

    static let idle = OverlayPlan(surface: .none, reflectionWindow: nil)

    var coversScreen: Bool {
        surface == .lockout
    }

    static func resolve(
        phase: EnforcementPhase,
        isEnforcingLockout: Bool,
        warningStage: WarningStage,
        isDaybreakPresented: Bool,
        isContinuingEveningReflection: Bool
    ) -> OverlayPlan {
        if isEnforcingLockout {
            return OverlayPlan(surface: .lockout, reflectionWindow: nil)
        }
        if phase == .warning {
            return OverlayPlan(surface: .warning(warningStage), reflectionWindow: nil)
        }
        let window: ReflectionWindow? = if isDaybreakPresented {
            .morning
        } else if isContinuingEveningReflection {
            .evening
        } else {
            nil
        }
        return OverlayPlan(surface: .none, reflectionWindow: window)
    }
}
