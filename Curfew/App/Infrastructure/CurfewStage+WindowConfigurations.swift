import AppKit
import CoreGraphics

/// Window configurations for each stage layer, kept beside ``CurfewStage``
/// so the stage body stays focused on what it renders.
extension CurfewStage {
    /// One window level above `.screenSaver` so lockout overlays sit above
    /// borderless presentation players while staying below
    /// `CGShieldingWindowLevel()` (Touch ID, SecurityAgent, login prompts).
    static let lockoutWindowLevel = NSWindow.Level(
        rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1
    )

    /// Window configuration for the translucent dim overlay shown during the
    /// warning phase. Mouse events pass through so normal interaction continues.
    /// Each window belongs to one Space (see ``SpaceWindows``), so a Space
    /// switch slides it in with the Space instead of hiding it mid-slide.
    static let warningWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: .screenSaver,
        ignoresMouseEvents: true,
        collectionBehavior: [.fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the full-screen lockout overlay. Sits one
    /// level above `.screenSaver` to beat borderless full-screen players while
    /// capturing mouse events. Like the warning, each window belongs to one
    /// Space (see ``RestWindowStore``): a window on every Space is hidden for
    /// the whole Space slide, which uncovered the desktop mid-swipe.
    static let lockoutWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: lockoutWindowLevel,
        ignoresMouseEvents: false,
        collectionBehavior: [.fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    /// Window configuration for the covering Sunrise and evening beats. Same
    /// commanding presence as the lockout so it owns the screen the moment it
    /// appears, and it takes the keyboard the same way, but it is *not*
    /// paired with the key interceptor: the person finishes it by starting
    /// the day. It shares the lock's windows, so it keeps one per Space too.
    static let daybreakWindowConfiguration = OverlayWindowConfiguration(
        styleMask: [.borderless, .nonactivatingPanel],
        level: lockoutWindowLevel,
        ignoresMouseEvents: false,
        collectionBehavior: [.fullScreenAuxiliary, .stationary, .ignoresCycle],
        isMovable: false,
        hidesOnDeactivate: false
    )

    func apply(configuration: OverlayWindowConfiguration, to window: NSWindow) {
        Self.apply(configuration: configuration, to: window)
    }

    static func apply(configuration: OverlayWindowConfiguration, to window: NSWindow) {
        let coversScreen = !configuration.ignoresMouseEvents
        window.isReleasedWhenClosed = false
        window.setAccessibilityModal(coversScreen)
        window.isOpaque = coversScreen
        window.backgroundColor = coversScreen ? .black : .clear
        if coversScreen {
            window.appearance = NSAppearance(named: .darkAqua)
        }
        window.hasShadow = false
        window.level = configuration.level
        window.ignoresMouseEvents = configuration.ignoresMouseEvents
        window.collectionBehavior = configuration.collectionBehavior
        window.isMovable = configuration.isMovable
        window.hidesOnDeactivate = configuration.hidesOnDeactivate
        window.canHide = configuration.canHide
    }
}
