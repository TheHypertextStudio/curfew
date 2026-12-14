/// Pure policy describing whether Curfew's lockout enforcement is fully
/// operational, and — when it isn't — why and how the user can repair it.
///
/// Kept free of any system dependency so it is trivially testable: callers feed
/// in the two facts that gate enforcement (Accessibility trust and the keyboard
/// shield's expected-vs-actual state) and get back a value carrying both the
/// machine-readable state and the user-facing remediation copy.
///
/// Surfaced as a settings/menu banner and a menu-bar badge so a silently
/// degraded shield (revoked Accessibility, a downed event tap) cannot masquerade
/// as active enforcement.
enum PrivilegedEnforcementAvailability: Equatable {
    case notRequired
    case ready
    case unavailable
    case unauthorized
    case stale
    case registrationFailed
}

enum EnforcementHealth: Equatable {
    /// Enforcement is fully operational — Accessibility is trusted and the
    /// keyboard shield is running whenever it is expected to be.
    case active

    /// Accessibility trust is missing, so the keyboard shield cannot run at all.
    case degradedNoAccessibility

    /// Accessibility is trusted and the shield was expected to be running, but
    /// its event tap is down — keystrokes are no longer being intercepted.
    case degradedTapDown

    /// Secure Keyboard Entry is active in another application during lockout,
    /// so macOS is withholding keystrokes from the event tap.
    case degradedSecureInput

    case degradedHelperUnavailable
    case degradedHelperUnauthorized
    case degradedHelperStale
    case degradedHelperRegistration

    /// Whether enforcement is fully operational. `true` only for ``active``.
    var isFullyActive: Bool {
        self == .active
    }

    /// Stable machine-readable diagnostic identifier surfaced to local CLI/status readers.
    var diagnosticCode: String? {
        switch self {
        case .active: nil
        case .degradedNoAccessibility: "no_accessibility"
        case .degradedTapDown: "tap_down"
        case .degradedSecureInput: "secure_input"
        case .degradedHelperUnavailable: "helper_unavailable"
        case .degradedHelperUnauthorized: "helper_unauthorized"
        case .degradedHelperStale: "helper_stale"
        case .degradedHelperRegistration: "helper_registration"
        }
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
    ///   - isSecureInputEnabled: Whether macOS Secure Keyboard Entry is active.
    /// - Returns: ``degradedNoAccessibility`` when trust is missing, otherwise
    ///   ``degradedTapDown`` when an expected tap is down, otherwise
    ///   ``degradedSecureInput`` when locked with Secure Keyboard Entry active,
    ///   otherwise ``active``.
    ///   An idle tap that is not expected to be running is healthy.
    static func resolve(
        isAccessibilityTrusted: Bool,
        tapExpectedActive: Bool,
        tapIsActive: Bool,
        isSecureInputEnabled: Bool = false,
        helperAvailability: PrivilegedEnforcementAvailability = .notRequired
    ) -> EnforcementHealth {
        if !isAccessibilityTrusted {
            .degradedNoAccessibility
        } else if tapExpectedActive, !tapIsActive {
            .degradedTapDown
        } else if tapExpectedActive, isSecureInputEnabled {
            .degradedSecureInput
        } else {
            switch helperAvailability {
            case .notRequired, .ready:
                .active
            case .unavailable:
                .degradedHelperUnavailable
            case .unauthorized:
                .degradedHelperUnauthorized
            case .stale:
                .degradedHelperStale
            case .registrationFailed:
                .degradedHelperRegistration
            }
        }
    }

    /// Short banner headline for a degraded state, or `nil` when ``active``.
    /// Names the unavailable capability without confusing readiness with lockout.
    var bannerTitle: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility:
            Self.noAccessibilityBannerTitle
        case .degradedTapDown:
            Self.tapDownBannerTitle
        case .degradedSecureInput:
            Self.secureInputBannerTitle
        case .degradedHelperUnauthorized:
            "Can't verify Curfew"
        case .degradedHelperUnavailable, .degradedHelperStale, .degradedHelperRegistration:
            Self.helperBannerTitle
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
        case .degradedSecureInput:
            Self.secureInputBannerDetail
        case .degradedHelperUnavailable:
            "The Curfew helper isn't connected. Set it up in Settings, under Protection."
        case .degradedHelperUnauthorized:
            "The Curfew helper couldn't verify Curfew. "
                + "Reinstall Curfew from the official website."
        case .degradedHelperStale:
            "The Curfew helper stopped answering. Quit and reopen Curfew."
        case .degradedHelperRegistration:
            "The Curfew helper couldn't start. Try again in Settings, under Protection."
        }
    }

    /// SF Symbol name for the menu-bar warning badge in a degraded state, or
    /// `nil` when ``active`` (no badge).
    var menuBarBadgeSymbol: String? {
        switch self {
        case .active:
            nil
        case .degradedNoAccessibility, .degradedTapDown, .degradedSecureInput,
             .degradedHelperUnavailable, .degradedHelperUnauthorized,
             .degradedHelperStale, .degradedHelperRegistration:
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
            "Accessibility access needed to block shortcuts during lockout."
        case .degradedTapDown:
            "Keyboard shortcut blocking was interrupted. Choose Restore shortcut blocking to retry."
        case .degradedSecureInput:
            "Secure Keyboard Entry is pausing shortcut blocking in another app."
        case .degradedHelperUnavailable:
            "The Curfew helper isn't connected. Set it up in Settings."
        case .degradedHelperUnauthorized:
            "The Curfew helper can't verify Curfew. Reinstall it from the official website."
        case .degradedHelperStale:
            "The Curfew helper stopped answering. Quit and reopen Curfew."
        case .degradedHelperRegistration:
            "The Curfew helper couldn't start. Try again in Settings."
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
        case .degradedSecureInput:
            Self.secureInputBannerTitle
        case .degradedHelperUnauthorized:
            "Can't verify Curfew"
        case .degradedHelperUnavailable, .degradedHelperStale, .degradedHelperRegistration:
            Self.helperBannerTitle
        }
    }

    /// Reassurance body shown in the Settings panel when enforcement is
    /// ``active``; the degraded cases use ``bannerDetail`` instead.
    static let activeSettingsDetail =
        "Curfew can block shortcuts during lockout."

    /// Whether this state should offer the "open Accessibility settings"
    /// fix-it affordance. An interrupted keyboard shield with permission already
    /// granted needs reconnection, not another permission prompt.
    var offersAccessibilityRemediation: Bool {
        self == .degradedNoAccessibility || self == .degradedTapDown
    }

    /// Headline shown when Accessibility trust is missing.
    static let noAccessibilityBannerTitle =
        "Keyboard shortcut blocking is unavailable"

    /// Remediation body shown when Accessibility trust is missing.
    static let noAccessibilityBannerDetail =
        "Curfew needs Accessibility access to block bypass shortcuts during lockout. "
            + "In System Settings → Privacy & Security, open Device Control and Data Access "
            + "or Accessibility, then turn on Curfew and return to the app."

    /// Headline shown when the expected keyboard shield tap is down.
    static let tapDownBannerTitle =
        "Keyboard shortcut blocking was interrupted"

    /// Remediation body shown when the expected keyboard shield tap is down.
    static let tapDownBannerDetail =
        "Curfew is no longer blocking bypass shortcuts. Choose Restore shortcut blocking "
            + "to retry. If access was revoked, grant Accessibility access in System Settings "
            + "and return to Curfew."

    /// Headline shown when Secure Keyboard Entry pauses shortcut blocking.
    static let secureInputBannerTitle =
        "Keyboard shortcut blocking is paused"

    /// Remediation body shown when Secure Keyboard Entry is active during lockout.
    static let secureInputBannerDetail =
        "Another app has Secure Keyboard Entry on, so macOS is holding keystrokes "
            + "from Curfew until that app loses focus."

    static let helperBannerTitle = "The Curfew helper needs attention"

    /// SF Symbol used for every degraded menu-bar badge.
    static let degradedBadgeSymbol = "exclamationmark.triangle.fill"
}

import CurfewKit
