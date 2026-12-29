import Foundation

enum AccountConnectionTone: Equatable {
    case neutral
    case ready
    case warning
}

struct AccountConnectionPresentation: Equatable {
    let title: String
    let detail: String
    let systemImage: String
    let tone: AccountConnectionTone
    let lastConfirmedAt: Date?

    init(
        title: String,
        detail: String,
        systemImage: String,
        tone: AccountConnectionTone,
        lastConfirmedAt: Date? = nil
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.tone = tone
        self.lastConfirmedAt = lastConfirmedAt
    }

    static func resolve(
        _ status: AccountSyncStatus,
        remoteEnforcementReady: Bool = true,
        remoteEnforcementSupported: Bool = true
    ) -> AccountConnectionPresentation {
        switch status {
        case .accountFree:
            accountFree
        case .connecting:
            connecting
        case .synchronized(let date):
            synchronized(
                at: date, remoteEnforcementReady: remoteEnforcementReady,
                remoteEnforcementSupported: remoteEnforcementSupported
            )
        case .pendingEncryption:
            pendingEncryption
        case .offline:
            offline
        case .rejected(let reason):
            rejected(reason: reason, requiresSameAccountSignIn: status.requiresSameAccountSignIn)
        }
    }

    private static var accountFree: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "This Mac is not connected",
                comment: "Account sync status title."
            ),
            detail: String(
                localized: "Connect a Curfew Account to use encrypted sync and remote control.",
                comment: "Account sync status detail."
            ),
            systemImage: "circle",
            tone: .neutral
        )
    }

    private static var connecting: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Connecting this Mac…",
                comment: "Account sync connecting title."
            ),
            detail: String(
                localized: "Curfew is securely connecting to your account. Your schedule is unchanged.",
                comment: "Account sync connecting detail."
            ),
            systemImage: "arrow.triangle.2.circlepath",
            tone: .neutral
        )
    }

    private static var pendingEncryption: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Encrypted changes are waiting to sync",
                comment: "Account sync pending encryption title."
            ),
            detail: String(
                localized: "Your encrypted changes haven’t synced yet.",
                comment: "Account sync pending encryption detail."
            ),
            systemImage: "lock.rotation",
            tone: .neutral
        )
    }

    private static var offline: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Remote control is offline",
                comment: "Account sync offline title."
            ),
            detail: String(
                localized: "Your schedule is unchanged. Curfew will reconnect automatically.",
                comment: "Account sync offline detail."
            ),
            systemImage: "wifi.slash",
            tone: .warning
        )
    }

    private static func rejected(
        reason: String,
        requiresSameAccountSignIn: Bool
    ) -> AccountConnectionPresentation {
        if requiresSameAccountSignIn {
            return reconnectPresentation
        }
        if reason == AccountSyncRejectionReason.localDeviceIdentityMissing ||
            reason == AccountSyncRejectionReason.localDeviceIdentityInvalid {
            return deviceRepairPresentation
        }
        guard reason == AccountSyncRejectionReason.accessDenied else {
            return applyFailedPresentation
        }
        return accessDeniedPresentation
    }

    private static var reconnectPresentation: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Reconnect this Mac to Curfew",
                comment: "Account sync reconnect title."
            ),
            detail: String(
                localized: """
                Curfew cannot authenticate this Mac right now. Sign in again with the same \
                account to restore remote control. Your local schedule stays unchanged.
                """,
                comment: "Account sync reconnect detail."
            ),
            systemImage: "exclamationmark.triangle.fill",
            tone: .warning
        )
    }

    private static var deviceRepairPresentation: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "This Mac needs device repair",
                comment: "Account sync device identity error title."
            ),
            detail: String(
                localized: """
                Curfew cannot use this Mac’s saved device identity. Remote control is paused; \
                your local schedule stays unchanged. Contact support before connecting this \
                Mac again.
                """,
                comment: "Account sync device identity error detail."
            ),
            systemImage: "exclamationmark.triangle.fill",
            tone: .warning
        )
    }

    private static var applyFailedPresentation: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Remote update couldn’t be applied",
                comment: "Account sync apply error title."
            ),
            detail: String(
                localized: """
                Curfew couldn’t apply a remote update on this Mac. Your schedule is unchanged. \
                Reopen Curfew and try again.
                """,
                comment: "Account sync apply error detail."
            ),
            systemImage: "exclamationmark.triangle.fill",
            tone: .warning
        )
    }

    private static var accessDeniedPresentation: AccountConnectionPresentation {
        AccountConnectionPresentation(
            title: String(
                localized: "Check this Mac’s account access",
                comment: "Account sync access denied title."
            ),
            detail: String(
                localized: """
                Curfew Account denied this Mac’s request. Its device access may have been removed. \
                Check this Mac in your account, then retry the connection if access is restored. \
                Your schedule is unchanged.
                """,
                comment: "Account sync access denied detail."
            ),
            systemImage: "exclamationmark.triangle.fill",
            tone: .warning
        )
    }

    private static func synchronized(
        at date: Date,
        remoteEnforcementReady: Bool,
        remoteEnforcementSupported: Bool
    ) -> AccountConnectionPresentation {
        if !remoteEnforcementSupported {
            return AccountConnectionPresentation(
                title: String(
                    localized: "Remote locks are unavailable",
                    comment: "Account sync unsupported build title."
                ),
                detail: String(
                    localized: "Install Curfew from the official website to use remote locks on this Mac.",
                    comment: "Account sync unsupported build detail."
                ),
                systemImage: "exclamationmark.triangle.fill",
                tone: .warning, lastConfirmedAt: date
            )
        }
        if !remoteEnforcementReady {
            return AccountConnectionPresentation(
                title: String(
                    localized: "Remote locks are not ready",
                    comment: "Account sync helper unavailable title."
                ),
                detail: String(
                    localized: """
                    This Mac is signed in, but the Curfew helper can't apply remote locks right \
                    now. Check it in Protection.
                    """,
                    comment: "Account sync helper unavailable detail."
                ),
                systemImage: "exclamationmark.triangle.fill",
                tone: .warning,
                lastConfirmedAt: date
            )
        }
        return AccountConnectionPresentation(
            title: String(localized: "This Mac is connected", comment: "Account sync ready title."),
            detail: String(
                localized: """
                Curfew is checking for remote commands. Choose which assistants and devices have \
                access in your account.
                """,
                comment: "Account sync ready detail."
            ),
            systemImage: "checkmark.circle.fill",
            tone: .ready,
            lastConfirmedAt: date
        )
    }
}
