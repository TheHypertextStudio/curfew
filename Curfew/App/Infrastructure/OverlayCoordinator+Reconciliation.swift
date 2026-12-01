import AppKit

@MainActor
extension OverlayCoordinator {
    /// Stable `CGDirectDisplayID` key for `screen` across `NSScreen.screens`
    /// array rebuilds and sleep/wake cycles.
    static func displayIdentifier(for screen: NSScreen) -> UInt32 {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber {
            return number.uint32Value
        }
        return UInt32(truncatingIfNeeded: ObjectIdentifier(screen).hashValue)
    }

    /// Applies baseline safety flags required for manual lifecycle management.
    static func configureBaseWindowProperties(on window: NSWindow) {
        // Non-controller windows crash under ARC if `close()` releases them.
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
    }

    /// Detaches the SwiftUI hosting view and closes `window` cleanly so its
    /// `CGXWindow` and `CAContext` are released immediately.
    static func tearDownWindow(_ window: NSWindow) {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    /// Removes and tears down windows whose display ID is no longer active.
    static func pruneStaleWindows(
        in windows: inout [UInt32: NSWindow],
        activeDisplayIDs: Set<UInt32>
    ) {
        let staleKeys = windows.keys.filter { !activeDisplayIDs.contains($0) }
        for key in staleKeys {
            if let staleWindow = windows.removeValue(forKey: key) {
                tearDownWindow(staleWindow)
            }
        }
    }
}
