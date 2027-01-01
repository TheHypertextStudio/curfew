import CurfewKit
import ServiceManagement

enum ShutdownPanelState: Equatable {
    case available
    case unavailable(message: String)

    static let availableExplanation = String(
        localized: """
        When enabled, Curfew tells System Events to shut down your Mac after lockout. The first \
        real shutdown attempt will trigger a macOS permission prompt. If you deny it, re-enable \
        Curfew > System Events in Privacy & Security > Automation.
        """,
        comment: "Explanation of automatic shutdown permission flow."
    )

    static let appleEventsUsageDescription = String(
        localized: """
        Curfew uses System Events to shut down your Mac after lockout when you turn on auto \
        shutdown.
        """,
        comment: "Automation usage description mirror."
    )

    static let unavailableMessage = String(
        localized: """
        Automatic shutdown isn't available in this version of Curfew. \
        Install Curfew from the official website to use it.
        """,
        comment: "Message when auto shutdown entitlement is unavailable."
    )

    static func resolve(isAvailable: Bool) -> ShutdownPanelState {
        if isAvailable {
            .available
        } else {
            .unavailable(message: unavailableMessage)
        }
    }
}

enum PrivilegedHelperStatusCopy {
    static func daemonDescription(for status: SMAppService.Status) -> String {
        switch status {
        case .enabled: String(localized: "Installed.", comment: "Daemon status enabled.")
        case .requiresApproval: String(
                localized: "Approval needed in System Settings.",
                comment: "Helper status requiring approval."
            )
        case .notRegistered, .notFound: String(
                localized: "Not installed.",
                comment: "Daemon status not installed."
            )
        @unknown default: String(localized: "Unknown status.", comment: "Unknown helper status.")
        }
    }

    static func loginItemDescription(for status: SMAppService.Status) -> String {
        switch status {
        case .enabled: String(localized: "On.", comment: "Login item status enabled.")
        case .requiresApproval: String(
                localized: "Approval needed in System Settings.",
                comment: "Helper status requiring approval."
            )
        case .notRegistered, .notFound: String(
                localized: "Not registered.",
                comment: "Login item status not registered."
            )
        @unknown default: String(localized: "Unknown status.", comment: "Unknown helper status.")
        }
    }
}
