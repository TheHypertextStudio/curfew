import AppKit
import CoreGraphics

/// Window configurations for each overlay kind, kept beside
/// ``OverlayCoordinator`` so the coordinator body stays focused on window
/// lifecycle.
extension OverlayCoordinator {
    /// One window level above `.screenSaver` so lockout overlays sit above
    /// borderless presentation players while staying below
    /// `CGShieldingWindowLevel()` (Touch ID, SecurityAgent, login prompts).
    static let lockoutWindowLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1
    )

    /// Window configuration for the translucent dim overlay shown during the
    /// warning phase. Mouse events pass through so normal interaction continues.
    static let warningWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: .screenSaver,
        ignoresMouseEvents: true,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the full-screen lockout overlay. Sits one
    /// level above `.screenSaver` to beat borderless full-screen players while
    /// capturing mouse events.
    static let lockoutWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: lockoutWindowLevel,
        ignoresMouseEvents: false,
        collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for reflection outside the lockout: Sunrise and an
    /// evening close-out carried past unlock. It is an ordinary app window the
    /// person can move, hide, switch away from or close, because Curfew must
    /// never cover the screen while the Mac is theirs to use.
    static let reflectionWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        level: .normal,
        ignoresMouseEvents: false,
        collectionBehavior: [.managed, .fullScreenPrimary],
        isMovable: true,
        hidesOnDeactivate: false,
        canHide: true
    )
}
