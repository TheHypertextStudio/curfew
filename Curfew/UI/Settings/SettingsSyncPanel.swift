import AppKit
import CurfewKit
import ServiceManagement
import SwiftUI

/// Curfew Account enrollment, recovery key management, and sync connection status.
struct SettingsSyncPanel: View {
    let accountEnrollment: AccountEnrollmentController
    @Binding var selection: SettingsSection

    var body: some View {
        Section {
            AccountEnrollmentControlsView(
                accountEnrollment: accountEnrollment,
                selection: $selection
            )
            DisclosureGroup("Encryption and account recovery") {
                Text(Self.accountSecurityNote).foregroundStyle(CurfewTheme.mutedInk)
            }
        } header: {
            Text("Curfew Account")
        } footer: {
            Text(Self.accountExplanation)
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
    let accountEnrollment: AccountEnrollmentController
    @Binding var selection: SettingsSection

    var body: some View {
        if case .storageUnavailable = accountEnrollment.state {
            AccountStorageUnavailableView(accountEnrollment: accountEnrollment)
        } else if case .ready(let enrollment) = accountEnrollment.state,
                  model.settings.accountSync.enrollment != enrollment {
            Label("Encrypted account sync is ready.", systemImage: "checkmark.shield")
                .onAppear {
                    model.settings.accountSync.enrollment = enrollment
                }
        } else if model.settings.accountSync.isEnrolled {
            enrolledControls
        } else {
            AccountOnboardingControlsView(accountEnrollment: accountEnrollment)
        }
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
        if model.featureFlags.privilegedHelperEnabled,
           !model.privilegedHelperManager.isRemoteLockEnforcementAvailable {
            helperStatusControl
        }
        if model.accountSyncEngine.syncStatus.requiresSameAccountSignIn {
            reconnectionControl
        }
        if case .rejected(AccountSyncRejectionReason.accessDenied) =
            model.accountSyncEngine.syncStatus {
            Button("Retry account connection") {
                if let enrollment = model.settings.accountSync.enrollment {
                    Task {
                        await model.accountSyncEngine
                            .retryAfterAccessReview(enrollment: enrollment)
                    }
                }
            }
            .buttonStyle(CurfewSecondaryButtonStyle())
        }
        AccountPortalLinkButton()
    }

    @ViewBuilder
    private var helperStatusControl: some View {
        if model.privilegedHelperManager.installationInProgress
            || model.privilegedHelperManager.repairInProgress {
            Label("Connecting background protection…", systemImage: "hourglass")
        } else if model.privilegedHelperManager.daemonStatus == .requiresApproval {
            Button("Approve Background Protection…") {
                if !model.isDemoSession {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            .buttonStyle(CurfewPrimaryButtonStyle())
        } else if model.privilegedHelperManager.daemonStatus == .enabled {
            Button("Review Background Protection") { selection = .general }
                .buttonStyle(CurfewPrimaryButtonStyle())
        } else {
            Button("Connect Background Protection…") {
                Task { await model.privilegedHelperManager.installAndConnectDaemon() }
            }
            .buttonStyle(CurfewPrimaryButtonStyle())
        }
    }

    @ViewBuilder
    private var reconnectionControl: some View {
        if case .signingIn = accountEnrollment.state {
            AccountSignInProgressView(accountEnrollment: accountEnrollment)
        } else {
            Button("Sign in again to reconnect this Mac") {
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
            .buttonStyle(CurfewPrimaryButtonStyle())
            if let message = accountEnrollment.enrollmentRetryError {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(CurfewTheme.warning)
            }
        }
    }
}
