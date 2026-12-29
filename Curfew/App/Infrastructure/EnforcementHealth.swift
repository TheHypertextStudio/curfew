import CurfewKit
import Foundation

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
            String(
                localized: "Can't verify Curfew",
                comment: "Health banner title when helper cannot verify app signature."
            )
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
            String(
                localized: "The Curfew helper isn't connected. Set it up in Settings, under Protection.",
                comment: "Health detail when helper is disconnected."
            )
        case .degradedHelperUnauthorized:
            String(
                localized: "The Curfew helper couldn't verify Curfew. Reinstall Curfew from the official website.",
                comment: "Health detail when helper rejects signature."
            )
        case .degradedHelperStale:
            String(
                localized: "The Curfew helper stopped answering. Quit and reopen Curfew.",
                comment: "Health detail when helper stopped answering."
            )
        case .degradedHelperRegistration:
            String(
                localized: "The Curfew helper couldn't start. Try again in Settings, under Protection.",
                comment: "Health detail when helper registration failed."
            )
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
            String(
                localized: "Accessibility access needed to block shortcuts during lockout.",
                comment: "Compact popover warning for missing Accessibility."
            )
        case .degradedTapDown:
            String(
                localized: "Keyboard shortcut blocking was interrupted. Choose Restore shortcut blocking to retry.",
                comment: "Compact popover warning for downed event tap."
            )
        case .degradedSecureInput:
            String(
                localized: "Secure Keyboard Entry is pausing shortcut blocking in another app.",
                comment: "Compact popover warning for Secure Input."
            )
        case .degradedHelperUnavailable:
            String(
                localized: "The Curfew helper isn't connected. Set it up in Settings.",
                comment: "Compact popover warning for missing helper."
            )
        case .degradedHelperUnauthorized:
            String(
                localized: "The Curfew helper can't verify Curfew. Reinstall it from the official website.",
                comment: "Compact popover warning for unauthorized helper."
            )
        case .degradedHelperStale:
            String(
                localized: "The Curfew helper stopped answering. Quit and reopen Curfew.",
                comment: "Compact popover warning for stale helper."
            )
        case .degradedHelperRegistration:
            String(
                localized: "The Curfew helper couldn't start. Try again in Settings.",
                comment: "Compact popover warning for helper registration failure."
            )
        }
    }

    /// Short status headline for the Settings enforcement panel. Unlike
    /// ``bannerTitle`` this is defined for ``active`` too, so the panel can
    /// state the healthy case plainly rather than vanishing.
    var settingsStatusTitle: String {
        switch self {
        case .active:
            String(
                localized: "Keyboard shortcut blocking is available",
                comment: "Healthy shortcut blocking status headline."
            )
        case .degradedNoAccessibility:
            Self.noAccessibilityBannerTitle
        case .degradedTapDown:
            Self.tapDownBannerTitle
        case .degradedSecureInput:
            Self.secureInputBannerTitle
        case .degradedHelperUnauthorized:
            String(
                localized: "Can't verify Curfew",
                comment: "Health banner title when helper cannot verify app signature."
            )
        case .degradedHelperUnavailable, .degradedHelperStale, .degradedHelperRegistration:
            Self.helperBannerTitle
        }
    }

    /// Reassurance body shown in the Settings panel when enforcement is
    /// ``active``; the degraded cases use ``bannerDetail`` instead.
    static let activeSettingsDetail = String(
        localized: "Curfew can block shortcuts during lockout.",
        comment: "Healthy shortcut blocking detail."
    )

    /// Whether this state should offer the "open Accessibility settings"
    /// fix-it affordance. An interrupted keyboard shield with permission already
    /// granted needs reconnection, not another permission prompt.
    var offersAccessibilityRemediation: Bool {
        self == .degradedNoAccessibility || self == .degradedTapDown
    }

    /// Headline shown when Accessibility trust is missing.
    static let noAccessibilityBannerTitle = String(
        localized: "Keyboard shortcut blocking is unavailable",
        comment: "Health title when Accessibility trust is missing."
    )

    /// Remediation body shown when Accessibility trust is missing.
    static let noAccessibilityBannerDetail = String(
        localized: """
        Curfew needs Accessibility access to block bypass shortcuts during lockout. In System \
        Settings → Privacy & Security, open Device Control and Data Access or Accessibility, then \
        turn on Curfew and return to the app.
        """,
        comment: "Remediation detail when Accessibility trust is missing."
    )

    /// Headline shown when the expected keyboard shield tap is down.
    static let tapDownBannerTitle = String(
        localized: "Keyboard shortcut blocking was interrupted",
        comment: "Health title when keyboard event tap is down."
    )

    /// Remediation body shown when the expected keyboard shield tap is down.
    static let tapDownBannerDetail = String(
        localized: """
        Curfew is no longer blocking bypass shortcuts. Choose Restore shortcut blocking to retry. \
        If access was revoked, grant Accessibility access in System Settings and return to Curfew.
        """,
        comment: "Remediation detail when keyboard event tap is down."
    )

    /// Headline shown when Secure Keyboard Entry pauses shortcut blocking.
    static let secureInputBannerTitle = String(
        localized: "Keyboard shortcut blocking is paused",
        comment: "Health title when Secure Input is enabled."
    )

    /// Remediation body shown when Secure Keyboard Entry is active during lockout.
    static let secureInputBannerDetail = String(
        localized: """
        Another app has Secure Keyboard Entry on, so macOS is holding keystrokes from Curfew \
        until that app loses focus.
        """,
        comment: "Remediation detail when Secure Input is enabled."
    )

    static let helperBannerTitle = String(
        localized: "The Curfew helper needs attention",
        comment: "Health title when helper needs setup or repair."
    )

    /// SF Symbol used for every degraded menu-bar badge.
    static let degradedBadgeSymbol = "exclamationmark.triangle.fill"
}
