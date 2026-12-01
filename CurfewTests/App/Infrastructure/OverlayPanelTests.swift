import AppKit
import CoreGraphics
@testable import Curfew
import Testing

@MainActor
struct OverlayPanelTests {
    @Test("OverlayPanel inherits from NSPanel and accepts key and main status")
    func panelCapabilities() {
        let configuration = OverlayCoordinator.lockoutWindowConfiguration
        let panel = OverlayPanel.make(
            frame: NSRect(x: 0, y: 0, width: 1200, height: 800),
            configuration: configuration,
            screen: nil
        )
        defer { panel.orderOut(nil) }

        #expect(panel is NSPanel)
        #expect(panel.isFloatingPanel)
        #expect(panel.canBecomeKey)
        #expect(panel.canBecomeMain)
        #expect(!panel.becomesKeyOnlyIfNeeded)
    }

    @Test("Click-through warning OverlayPanel only becomes key when needed")
    func warningPanelBecomesKeyOnlyIfNeeded() {
        let panel = OverlayPanel.make(
            frame: NSRect(x: 0, y: 0, width: 1200, height: 800),
            configuration: OverlayCoordinator.warningWindowConfiguration,
            screen: nil
        )
        defer { panel.orderOut(nil) }

        #expect(panel.isFloatingPanel)
        #expect(panel.becomesKeyOnlyIfNeeded)
    }

    @Test("OverlayPanel keeps full display frame unconstrained above menu bar and notch")
    func constrainFrameRectPassthrough() {
        let panel = OverlayPanel.make(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            configuration: OverlayCoordinator.lockoutWindowConfiguration,
            screen: nil
        )
        defer { panel.orderOut(nil) }

        let target = NSRect(x: -1440, y: 0, width: 1440, height: 900)
        #expect(panel.constrainFrameRect(target, to: NSScreen.main) == target)
    }

    @Test("Daybreak overlay windows are created as OverlayPanel instances")
    func daybreakWindowUsesOverlayPanel() {
        let window = OverlayWindowReconciler.makeDaybreakWindow(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600),
            screen: nil
        )
        defer { window.orderOut(nil) }

        #expect(window is OverlayPanel)
    }

    /// Setting `isFloatingPanel` resets a panel to the floating level, which
    /// leaves the menu bar, the Dock and other floating windows above the lock.
    @Test("A configured overlay panel keeps its configured level")
    func configuredPanelKeepsItsLevel() {
        for configuration in [
            OverlayCoordinator.lockoutWindowConfiguration,
            OverlayCoordinator.warningWindowConfiguration
        ] {
            let panel = OverlayPanel.make(
                frame: NSRect(x: 0, y: 0, width: 800, height: 600),
                configuration: configuration
            )
            defer { panel.orderOut(nil) }
            OverlayCoordinator().apply(configuration: configuration, to: panel)
            #expect(panel.level == configuration.level)
        }
    }

    @Test("Lockout window level sits one step above the screenSaver window level")
    func lockoutLevelExceedsScreenSaver() {
        let screenSaverLevel = Int(CGWindowLevelForKey(.screenSaverWindow))
        #expect(OverlayCoordinator.lockoutWindowLevel.rawValue == screenSaverLevel + 1)
    }
}
