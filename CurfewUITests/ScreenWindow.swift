import AppKit

/// One window the WindowServer has on screen, whichever app owns it.
struct ScreenWindow {
    let owner: String
    let bounds: CGRect
    let layer: Int
    let alpha: Double

    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "WindowServer",
        "AutomationModeUI"
    ]

    /// Every window on screen, front to back.
    static func onScreen() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(
                owner: entry[kCGWindowOwnerName as String] as? String ?? "",
                bounds: frame,
                layer: (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0,
                alpha: (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            )
        }
    }

    /// The front window that covers the whole main display.
    static func frontLarge() -> ScreenWindow? {
        let display = CGDisplayBounds(CGMainDisplayID())
        return onScreen().first { window in
            window.layer >= 0 && window.alpha >= 0.1
                && !ignoredOwners.contains(window.owner)
                && window.bounds.contains(display)
        }
    }

    /// Whether Curfew's covering screen is the front full-display window.
    static func curfewCoversDisplay() -> Bool {
        guard let window = frontLarge() else { return false }
        // Debug builds are named "Curfew Dev".
        return window.owner.hasPrefix("Curfew")
            && window.layer > Int(CGWindowLevelForKey(.screenSaverWindow))
    }
}
