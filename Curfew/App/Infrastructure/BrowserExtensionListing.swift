import AppKit
import CurfewKit

/// Where people add Curfew's extension. Builds made before the extension has
/// a Chrome Web Store ID have no listing to open.
nonisolated enum BrowserExtensionListing {
    static var url: URL? {
        url(extensionID: Bundle.main.object(
            forInfoDictionaryKey: "CurfewBrowserExtensionID"
        ) as? String ?? "")
    }

    static func url(extensionID: String) -> URL? {
        guard extensionID.count == 32,
              extensionID.allSatisfy({ ("a" ... "p").contains($0) }) else { return nil }
        return URL(string: "https://chromewebstore.google.com/detail/\(extensionID)")
    }

    /// Chrome settings appear once people can add the extension, or for anyone
    /// who already has it. Before that, they would ask for something nobody can do.
    static func showsChromeSettings(setupIsComplete: Bool, listing: URL? = url) -> Bool {
        setupIsComplete || listing != nil
    }

    /// Only Chrome can add the extension, so the listing opens there even when
    /// another browser is the default.
    @MainActor
    static func open(_ url: URL) {
        let workspace = NSWorkspace.shared
        guard let chrome = workspace.urlForApplication(
            withBundleIdentifier: WorkBlockBrowsers.workBrowserBundleID
        ) else {
            workspace.open(url)
            return
        }
        workspace.open(
            [url],
            withApplicationAt: chrome,
            configuration: NSWorkspace.OpenConfiguration()
        )
    }
}
