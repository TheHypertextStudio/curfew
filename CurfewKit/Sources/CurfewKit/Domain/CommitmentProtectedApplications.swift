import Foundation

/// Applications that must remain reachable during local restrictions.
public enum CommitmentProtectedApplications {
    private static let identifiers: Set<String> = [
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.loginwindow",
        "com.apple.dock",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.securityagent",
        "studio.hypertext.apps.curfew",
        "studio.hypertext.apps.curfew.dev",
        "studio.hypertext.apps.curfew.studio.dev",
        "studio.hypertext.curfew",
        "studio.hypertext.curfew.dev",
        "studio.hypertext.curfew.studio.dev"
    ]

    public static func contains(_ identifier: String, ownBundleIdentifier: String?) -> Bool {
        let candidate = identifier.lowercased()
        return identifiers.contains(candidate) || ownBundleIdentifier?.lowercased() == candidate
    }
}
