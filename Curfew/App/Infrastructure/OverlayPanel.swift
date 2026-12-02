import AppKit

/// Floating borderless `NSPanel` host shared by warning, lockout, and daybreak
/// overlays so WindowServer renders them across native full-screen Spaces and
/// never clamps them below the menu bar or display notch.
@MainActor
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    /// AppKit clamps ordinary borderless windows below the menu bar and notch;
    /// full-screen overlays must keep the full display frame unchanged.
    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }

    static func make(
        frame: NSRect,
        configuration: OverlayWindowConfiguration,
        screen: NSScreen? = nil
    ) -> OverlayPanel {
        let panel = OverlayPanel(
            contentRect: frame,
            styleMask: configuration.styleMask,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = configuration.ignoresMouseEvents
        return panel
    }
}
