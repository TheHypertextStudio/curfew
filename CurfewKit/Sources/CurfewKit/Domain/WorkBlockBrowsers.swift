import Foundation

/// During a work block, sites go through Chrome, where the Curfew extension
/// enforces them. Every other browser is an unguarded way around that, so it
/// is blocked as an app and cannot be allowed with a reason.
public nonisolated enum WorkBlockBrowsers {
    public static let workBrowserBundleID = "com.google.Chrome"

    /// Browsers Curfew recognizes. An unknown browser is still blocked as an
    /// ordinary app unless a profile lists it.
    public static let otherBrowserBundleIDs: Set<String> = [
        "com.apple.safari", "com.apple.safaritechnologypreview",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "com.microsoft.edgemac", "com.microsoft.edgemac.beta", "com.microsoft.edgemac.dev",
        "com.brave.browser", "com.brave.browser.beta", "com.brave.browser.nightly",
        "company.thebrowser.browser", "company.thebrowser.dia",
        "com.operasoftware.opera", "com.operasoftware.operagx",
        "com.vivaldi.vivaldi", "org.chromium.chromium",
        "com.google.chrome.canary", "com.google.chrome.beta", "com.google.chrome.dev",
        "com.kagi.kagimacos", "com.duckduckgo.macos.browser", "app.zen-browser.zen",
        "org.torproject.torbrowser", "net.imput.helium", "ai.perplexity.comet"
    ]

    public static func isWorkBrowser(_ bundleID: String) -> Bool {
        bundleID.lowercased() == workBrowserBundleID.lowercased()
    }

    public static func isOtherBrowser(_ bundleID: String) -> Bool {
        otherBrowserBundleIDs.contains(bundleID.lowercased())
    }
}

/// One Chrome profile's latest report of whether one of its windows has focus.
/// The extension keeps a random key per profile, so Curfew can tell profiles
/// apart without learning their names.
public nonisolated struct BrowserProfileFocus: Codable, Equatable, Sendable {
    public let profileKey: String
    public let focused: Bool
    public let reportedAt: Date
    public let seenAt: Date

    public init(profileKey: String, focused: Bool, reportedAt: Date, seenAt: Date) {
        self.profileKey = profileKey
        self.focused = focused
        self.reportedAt = reportedAt
        self.seenAt = seenAt
    }
}

/// Decides whether the Chrome window in front belongs to a profile that runs
/// the Curfew extension. A profile without the extension never reports, so
/// it shows up as Chrome in front with no profile claiming focus.
public nonisolated enum ChromeProfileCheck {
    public enum State: Equatable, Sendable {
        case extensionProfile
        case profileWithoutExtension
        /// Chrome just came forward and the extension has not had time to report.
        case pending
    }

    /// How long the extension gets to report focus after Chrome comes forward.
    public static let grace: TimeInterval = 1.5
    /// A focus claim from a profile that has not reported for this long is
    /// ignored, because the extension may have been removed or turned off.
    public static let freshness: TimeInterval = 90

    public static func state(
        reports: [BrowserProfileFocus],
        chromeFrontSince: Date,
        now: Date
    ) -> State {
        let fresh = reports.filter { now.timeIntervalSince($0.seenAt) <= freshness }
        // Each profile only sees its own windows, so a blur from one profile
        // never revokes another profile's claim.
        if fresh.contains(where: \.focused) {
            return .extensionProfile
        }
        let lastReport = fresh.map(\.reportedAt).max() ?? .distantPast
        let settledSince = max(chromeFrontSince, lastReport)
        return now.timeIntervalSince(settledSince) < grace ? .pending : .profileWithoutExtension
    }
}
