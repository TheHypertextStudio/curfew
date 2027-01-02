import AppKit
import CurfewKit
import ServiceManagement
import SwiftUI

/// Curfew Account enrollment, recovery and connection status.
struct SettingsSyncPanel: View {
    let accountEnrollment: AccountEnrollmentController
    @Binding var selection: SettingsSection
    @Binding var accountRecoveryKey: String
    @Binding var recoveryKeyExportMessage: String

    var body: some View {
        SettingsGroup("Curfew Account", footer: Self.accountExplanation) {
            AccountEnrollmentControlsView(
                accountEnrollment: accountEnrollment,
                selection: $selection,
                accountRecoveryKey: $accountRecoveryKey,
                recoveryKeyExportMessage: $recoveryKeyExportMessage
            )
            SettingsDetailRow(
                title: "Encryption and account recovery",
                identifier: "account-encryption"
            ) {
                SettingsGroup(footer: Self.accountSecurityNote) {}
            }
        }
    }

    static let accountExplanation = """
    An optional account lets your phone lock this Mac. Remote control stays off until \
    you turn it on; local schedules and offline licenses work without an account.
    """

    static let accountSecurityNote = """
    Your enrolled device creates the encryption key; the service cannot read your settings. \
    2FA backup codes recover sign-in, while your Curfew Recovery Key recovers encrypted data.
    """
}

private struct AccountEnrollmentControlsView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let accountEnrollment: AccountEnrollmentController
    @Binding var selection: SettingsSection
    @Binding var accountRecoveryKey: String
    @Binding var recoveryKeyExportMessage: String

    var body: some View {
        Group {
            if case .storageUnavailable = accountEnrollment.state {
                AccountStorageUnavailableView(accountEnrollment: accountEnrollment)
                    .transition(.opacity)
            } else if case .ready(let enrollment) = accountEnrollment.state,
                      model.settings.accountSync.enrollment != enrollment {
                SettingsActionRow(
                    title: "Connected", detail: "Encrypted account sync is ready.", actionTitle: nil
                )
                .transition(.opacity)
            } else if model.settings.accountSync.isEnrolled {
                enrolledControls
                    .transition(.opacity)
            } else {
                AccountOnboardingControlsView(
                    accountEnrollment: accountEnrollment,
                    accountRecoveryKey: $accountRecoveryKey,
                    recoveryKeyExportMessage: $recoveryKeyExportMessage
                )
                .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: accountEnrollment.state
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.settings.accountSync.isEnrolled
        )
    }

    @ViewBuilder
    private var enrolledControls: some View {
        AccountConnectionStatusView(
            engine: model.accountSyncEngine,
            remoteEnforcementReady: model.featureFlags.privilegedHelperEnabled
                && model.privilegedHelperManager.isRemoteLockEnforcementAvailable,
            remoteEnforcementSupported: model.featureFlags.privilegedHelperEnabled
        )
        if !model.featureFlags.privilegedHelperEnabled {
            Link(
                "Get Curfew",
                destination: CurfewServiceEndpoints.production.accountPortal
                    .deletingLastPathComponent()
            )
            .buttonStyle(CurfewSecondaryButtonStyle())
            .accessibilityIdentifier("settings-get-curfew")
        }
        helperControls
        reconnectionControls
        if case .rejected(AccountSyncRejectionReason.accessDenied) =
            model.accountSyncEngine.syncStatus {
            SettingsActionRow(
                title: "Access was denied",
                detail: "Check this Mac's access in your account, then try again.",
                tone: .warning,
                actionTitle: "Retry account connection"
            ) {
                if let enrollment = model.settings.accountSync.enrollment {
                    Task {
                        await model.accountSyncEngine
                            .retryAfterAccessReview(enrollment: enrollment)
                    }
                }
            }
        }
        if model.accountSyncEngine.isNearbyUnlockBlocked {
            SettingsActionRow(
                title: "Unlock without internet",
                detail: "Curfew can't use your local network.",
                tone: .warning,
                actionTitle: "Open Settings…"
            ) {
                if let url = URL(
                    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork"
                ) {
                    openURL(url)
                }
            }
        }
        AccountPortalLinkButton()
    }

    @ViewBuilder
    private var helperControls: some View {
        if model.featureFlags.privilegedHelperEnabled,
           !model.privilegedHelperManager.isRemoteLockEnforcementAvailable {
            let helper = model.privilegedHelperManager
            if helper.installationInProgress || helper.repairInProgress {
                SettingsActionRow(
                    title: "Remote locks", detail: "Connecting the Curfew helper…",
                    actionTitle: nil
                )
            } else if helper.daemonStatus == .requiresApproval {
                SettingsActionRow(
                    title: "Remote locks", detail: "They need the Curfew helper.",
                    tone: .warning, actionTitle: "Allow helper…"
                ) {
                    if !model.isDemoSession {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
            } else if helper.daemonStatus == .enabled {
                SettingsActionRow(
                    title: "Remote locks", detail: "They need the Curfew helper.",
                    tone: .warning, actionTitle: "Check helper"
                ) { selection = .general }
            } else {
                SettingsActionRow(
                    title: "Remote locks", detail: "They need the Curfew helper.",
                    tone: .warning, actionTitle: "Set up helper…"
                ) {
                    Task { await helper.installAndConnectDaemon() }
                }
            }
        }
    }

    @ViewBuilder
    private var reconnectionControls: some View {
        if model.accountSyncEngine.syncStatus.requiresSameAccountSignIn {
            if case .signingIn = accountEnrollment.state {
                AccountSignInProgressView(accountEnrollment: accountEnrollment)
            } else {
                SettingsActionRow(
                    title: "Sign in again",
                    detail: accountEnrollment.enrollmentRetryError
                        ?? "Use the same Curfew account to reconnect this Mac.",
                    tone: .warning,
                    actionTitle: "Sign in"
                ) {
                    if let enrollment = model.settings.accountSync.enrollment {
                        Task {
                            guard await accountEnrollment.reconnectEnrolledMac(enrollment),
                                  model.settings.accountSync.enrollment == enrollment
                            else { return }
                            await model.accountSyncEngine
                                .reconnectAfterAuthentication(enrollment: enrollment)
                        }
                    }
                }
            }
        }
    }
}
