/// Pure policy describing whether Curfew's keyboard shortcut blocking is
/// available, and — when it isn't — why and how the user can repair it.
///
/// Kept free of any system dependency so it is trivially testable: callers feed
/// in the two facts that gate enforcement (Accessibility trust and the keyboard
/// shield's expected-vs-actual state) and get back a value carrying both the
/// machine-readable state and the user-facing remediation copy.
///
/// Surfaced as a settings/menu banner and a menu-bar badge so a silently
/// degraded shield (revoked Accessibility, a downed event tap) cannot masquerade
/// as active enforcement.
enum EnforcementHealth: Equatable {
    /// Enforcement is fully operational — Accessibility is trusted and the
    /// keyboard shield is running whenever it is expected to be.
    case active

    /// Accessibility trust is missing, so the keyboard shield cannot run at all.
    case degradedNoAccessibility

    /// Accessibility is trusted and the shield was expected to be running, but
    /// its event tap is down — keystrokes are no longer being intercepted.
    case degradedTapDown

    /// Whether enforcement is fully operational. `true` only for ``active``.
    var isFullyActive: Bool {
        self == .active
    }

    /// Resolves the enforcement health from the facts that gate the keyboard
    /// shield.
    ///
    /// - Parameters:
    ///   - isAccessibilityTrusted: Whether the app currently holds Accessibility
    ///     trust (`AXIsProcessTrusted`). Without it the shield cannot run.
    ///   - tapExpectedActive: Whether the event tap is supposed to be running
    ///     right now (typically `true` only during an active lockout).
    ///   - tapIsActive: Whether the event tap is actually enabled.
    /// - Returns: ``degradedNoAccessibility`` when trust is missing, otherwise
    ///   ``degradedTapDown`` when an expected tap is down, otherwise ``active``.
    ///   An idle tap that is not expected to be running is healthy.
    static func resolve(
        isAccessibilityTrusted: Bool,
        tapExpectedActive: Bool,
        tapIsActive: Bool
    ) -> EnforcementHealth {
        if !isAccessibilityTrusted {
            .degradedNoAccessibility
        } else if tapExpectedActive, !tapIsActive {
            .degradedTapDown
        } else {
            .active
        }
    }

    /// Short banner headline for a degraded state, or `nil` when ``active``.
    /// Both degraded headlines name the unavailable shortcut blocking.
    var bannerTitle: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility:
            Self.noAccessibilityBannerTitle
        case .degradedTapDown:
            Self.tapDownBannerTitle
        }
    }

    /// Longer banner body explaining how to restore enforcement for a degraded
    /// state, or `nil` when ``active``.
    var bannerDetail: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility:
            Self.noAccessibilityBannerDetail
        case .degradedTapDown:
            Self.tapDownBannerDetail
        }
    }

    /// SF Symbol name for the menu-bar warning badge in a degraded state, or
    /// `nil` when ``active`` (no badge).
    var menuBarBadgeSymbol: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility, .degradedTapDown:
            Self.degradedBadgeSymbol
        }
    }

    /// Single-line message for the tight menu-bar popover, or `nil` when
    /// ``active`` (the popover shows no warning row). Deliberately terser than
    /// ``bannerDetail`` because the popover is fixed-width with little vertical
    /// room; the full remediation steps live in the main window and Settings.
    var compactPopoverMessage: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility:
            "Curfew needs Accessibility access to block bypass shortcuts."
        case .degradedTapDown:
            "Keyboard shortcut blocking was interrupted."
        }
    }

    /// Short status headline for the Settings enforcement panel. Unlike
    /// ``bannerTitle`` this is defined for ``active`` too, so the panel can
    /// state the healthy case plainly rather than vanishing.
    var settingsStatusTitle: String {
        switch self {
        case .active:
            "Keyboard shortcut blocking is available"
        case .degradedNoAccessibility:
            Self.noAccessibilityBannerTitle
        case .degradedTapDown:
            Self.tapDownBannerTitle
        }
    }

    /// Reassurance body shown in the Settings panel when enforcement is
    /// ``active``; the degraded cases use ``bannerDetail`` instead.
    static let activeSettingsDetail =
        "Curfew has Accessibility access. It blocks bypass shortcuts during lockout."

    /// Whether this state should offer the "open Accessibility settings"
    /// fix-it affordance. `true` for every degraded case: the action requests
    /// a missing grant or retries shortcut blocking when trust is available; and
    /// `false` when ``active``.
    var offersAccessibilityRemediation: Bool {
        !isFullyActive
    }

    /// Headline shown when Accessibility trust is missing.
    static let noAccessibilityBannerTitle =
        "Keyboard shortcut blocking is unavailable"

    /// Remediation body shown when Accessibility trust is missing.
    static let noAccessibilityBannerDetail =
        "Curfew needs Accessibility access to block bypass shortcuts during lockout. "
            + "Grant Accessibility to Curfew in System Settings → Privacy & "
            + "Security → Accessibility, then return to Curfew."

    /// Headline shown when the expected keyboard shield tap is down.
    static let tapDownBannerTitle =
        "Keyboard shortcut blocking was interrupted"

    /// Remediation body shown when the expected keyboard shield tap is down.
    static let tapDownBannerDetail =
        "Curfew is no longer blocking bypass shortcuts. Choose Restore Shortcut Blocking "
            + "to retry. If access was revoked, grant Accessibility access in System Settings "
            + "and return to Curfew."

    /// SF Symbol used for every degraded menu-bar badge.
    static let degradedBadgeSymbol = "exclamationmark.triangle.fill"
}
