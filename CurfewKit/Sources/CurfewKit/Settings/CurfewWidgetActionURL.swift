import Foundation

/// Actions a sandboxed widget or Control Center control can ask the main app
/// to surface without bypassing in-app confirmation.
public enum CurfewWidgetAction: Equatable, Sendable {
    /// Opens Today so the person can use the hold-to-confirm "More time" control.
    case moreTime
}

/// Builds and strictly validates flavor-scoped widget action URLs matching
/// `CURFEW_LICENSE_SCHEME` in `Curfew/Info.plist`.
public enum CurfewWidgetActionURL {
    public static func scheme(for flavor: CurfewFlavor = .current) -> String {
        flavor == .development ? "curfew-dev" : "curfew"
    }

    public static func moreTimeURL(for flavor: CurfewFlavor = .current) -> URL {
        // The scheme and host are static ASCII literals for every flavor.
        URL(string: "\(scheme(for: flavor))://more-time")!
    }

    public static func action(
        from url: URL,
        flavor: CurfewFlavor = .current
    ) -> CurfewWidgetAction? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme(for: flavor),
              components.host?.lowercased() == "more-time",
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.path.isEmpty,
              components.query == nil,
              components.fragment == nil
        else {
            return nil
        }
        return .moreTime
    }
}
