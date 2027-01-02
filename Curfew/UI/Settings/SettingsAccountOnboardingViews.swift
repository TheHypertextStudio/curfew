import AppKit
import CurfewKit
import SwiftUI
import UniformTypeIdentifiers

/// Renders the states before this Mac is enrolled for ``SettingsSyncPanel``.
struct AccountOnboardingControlsView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let accountEnrollment: AccountEnrollmentController
    // Owned by SettingsView so a half-typed key survives switching pages.
    @Binding var accountRecoveryKey: String
    @Binding var recoveryKeyExportMessage: String

    var body: some View {
        switch accountEnrollment.state {
        case .accountFree:
            SettingsActionRow(
                title: "Not signed in",
                detail: "Sign in to sync your schedule and allow remote control.",
                actionTitle: "Sign in"
            ) {
                Task { await accountEnrollment.signIn() }
            }
            AccountPortalLinkButton()
        case .storageUnavailable:
            AccountStorageUnavailableView(accountEnrollment: accountEnrollment)
        case .signingIn:
            AccountSignInProgressView(accountEnrollment: accountEnrollment)
        case .connectingDevice:
            SettingsActionRow(
                title: "Connecting", detail: "Securely connecting this Mac…", actionTitle: nil
            )
        case .finishDeviceConnection:
            SettingsActionRow(
                title: "Almost connected",
                detail: enrollmentRetryDetail ?? "You’re signed in, but this Mac isn’t "
                    + "connected yet.",
                tone: .warning,
                actionTitle: "Finish connecting"
            ) {
                Task { await accountEnrollment.signIn() }
            }
        case .finishDeviceRegistration:
            SettingsActionRow(
                title: "Almost connected",
                detail: enrollmentRetryDetail ?? (accountEnrollment.requiresReauthorization
                    ? "Sign in again with the same account to connect this Mac."
                    : "You’re signed in, but this Mac isn’t connected yet."),
                tone: .warning,
                actionTitle: accountEnrollment.requiresReauthorization
                    ? "Sign in"
                    : "Finish connecting this Mac"
            ) {
                Task {
                    if accountEnrollment.requiresReauthorization {
                        await accountEnrollment.reauthorizeSavedEnrollment()
                    } else {
                        await accountEnrollment.finishDeviceRegistration()
                    }
                }
            }
            .disabled(
                accountEnrollment.isFinishingEnrollment
                    || (accountEnrollment.requiresReauthorization
                        && !accountEnrollment.canReauthorizeSavedEnrollment)
            )
        case .finishRecoverySetup:
            SettingsActionRow(
                title: "Recovery setup isn't finished",
                detail: enrollmentRetryDetail ?? (accountEnrollment.requiresReauthorization
                    ? "This Mac is registered. Sign in again with the same account to "
                    + "finish recovery setup."
                    : "You’re signed in and this Mac is registered. Finish "
                    + "recovery setup before you turn on remote control."),
                tone: .warning,
                actionTitle: accountEnrollment.requiresReauthorization
                    ? "Sign in"
                    : "Finish recovery setup"
            ) {
                Task {
                    if accountEnrollment.requiresReauthorization {
                        await accountEnrollment.reauthorizeSavedEnrollment()
                    } else {
                        await accountEnrollment.finishRecoverySetup()
                    }
                }
            }
            .disabled(
                accountEnrollment.isFinishingEnrollment
                    || (accountEnrollment.requiresReauthorization
                        && !accountEnrollment.canReauthorizeSavedEnrollment)
            )
        case .saveRecoveryKey(let key, _):
            saveRecoveryKeyControls(key: key)
        case .enterRecoveryKey:
            enterRecoveryKeyControls
        case .ready:
            SettingsActionRow(
                title: "Connected", detail: "Encrypted account sync is ready.", actionTitle: nil
            )
        case .failed(let message):
            SettingsActionRow(
                title: "Couldn't connect this Mac",
                detail: message,
                tone: .warning,
                actionTitle: "Try again"
            ) {
                Task { await accountEnrollment.signIn() }
            }
            AccountPortalLinkButton()
        }
    }

    @ViewBuilder
    private func saveRecoveryKeyControls(key: String) -> some View {
        Text(
            "Save this Recovery Key outside Curfew. "
                + "Copy it to a password manager or save a private file. "
                + "Account recovery codes cannot restore encrypted Curfew data."
        )
        .font(CurfewTypography.bodyEmphasis(13))
        .foregroundStyle(CurfewTheme.warning)
        .fixedSize(horizontal: false, vertical: true)
        Text(key)
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
            .accessibilityLabel("Curfew Recovery Key")
        recoveryKeyActions(key: key)
        if !recoveryKeyExportMessage.isEmpty {
            Text(recoveryKeyExportMessage)
                .font(CurfewTypography.body(12))
                .foregroundStyle(CurfewTheme.mutedInk)
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
        Button("Key saved") {
            Task {
                if let enrollment = await accountEnrollment.acknowledgeSavedRecoveryKey() {
                    model.settings.accountSync.enrollment = enrollment
                }
            }
        }
        .buttonStyle(CurfewPrimaryButtonStyle())
        .accessibilityIdentifier("settings-confirm-recovery-key-saved")
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: recoveryKeyExportMessage
        )
        .disabled(accountEnrollment.isFinishingEnrollment)
    }

    private func recoveryKeyActions(key: String) -> some View {
        HStack {
            Button {
                recoveryKeyExportMessage = AccountRecoveryKeyClipboard.copy(key)
                    ? "Recovery Key copied. Curfew clears it from the clipboard "
                    + "after one minute."
                    : "Curfew could not copy the Recovery Key. Select and copy it manually."
            } label: {
                Label("Copy recovery key", systemImage: "doc.on.doc")
            }
            .buttonStyle(CurfewSecondaryButtonStyle())
            .accessibilityIdentifier("settings-copy-recovery-key")

            Button {
                saveRecoveryKey(key)
            } label: {
                Label("Save recovery key…", systemImage: "arrow.down.doc")
            }
            .buttonStyle(CurfewSecondaryButtonStyle())
            .accessibilityIdentifier("settings-save-recovery-key")
        }
    }

    @ViewBuilder
    private var enterRecoveryKeyControls: some View {
        SecureField("Curfew Recovery Key", text: $accountRecoveryKey)
            .textFieldStyle(.roundedBorder)
        enrollmentRetryStatus
        if accountEnrollment.requiresReauthorization {
            Text(
                "Sign in again with the same Curfew account, then restore your "
                    + "encrypted data with this Mac’s Recovery Key."
            )
            .font(CurfewTypography.bodyEmphasis(13))
            .foregroundStyle(CurfewTheme.warning)
            .fixedSize(horizontal: false, vertical: true)
            Button("Sign in") {
                Task { await accountEnrollment.reauthorizeSavedEnrollment() }
            }
            .buttonStyle(CurfewPrimaryButtonStyle())
            .disabled(!accountEnrollment.canReauthorizeSavedEnrollment)
        }
        Text(
            "The Recovery Key stays on this Mac. Curfew sends only the encrypted envelope."
        )
        .font(CurfewTypography.body(12))
        .foregroundStyle(CurfewTheme.mutedInk)
        Button("Restore encrypted account") {
            Task {
                await accountEnrollment.restore(recoveryKey: accountRecoveryKey)
                if case .ready(let enrollment) = accountEnrollment.state {
                    model.settings.accountSync.enrollment = enrollment
                    accountRecoveryKey = ""
                }
            }
        }
        .buttonStyle(CurfewPrimaryButtonStyle())
        .disabled(
            accountRecoveryKey.isEmpty
                || accountEnrollment.requiresReauthorization
        )
    }

    /// A retry problem replaces the row's explanation rather than adding a row.
    private var enrollmentRetryDetail: String? {
        accountEnrollment.isFinishingEnrollment
            ? "Finishing secure connection…" : accountEnrollment.enrollmentRetryError
    }

    @ViewBuilder
    private var enrollmentRetryStatus: some View {
        if accountEnrollment.isFinishingEnrollment {
            ProgressView("Finishing secure connection…")
        } else if let message = accountEnrollment.enrollmentRetryError {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(CurfewTheme.warning)
        }
    }

    private func saveRecoveryKey(_ key: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = AccountRecoveryKeyDocument.suggestedFilename
        panel.message = "This file can restore your encrypted Curfew data. Keep it private."
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            do {
                try AccountRecoveryKeyDocument(recoveryKey: key).write(to: destination)
                recoveryKeyExportMessage = "Recovery Key saved. Keep the file somewhere private."
            } catch {
                recoveryKeyExportMessage = "Curfew could not save the Recovery Key. "
                    + "Try another location."
                NSApp.presentError(error)
            }
        }
    }
}

/// Shown when saved sign-in or device credentials cannot be read.
struct AccountStorageUnavailableView: View {
    let accountEnrollment: AccountEnrollmentController

    var body: some View {
        SettingsActionRow(
            title: "Curfew can’t check this Mac’s saved account connection right now.",
            detail: "Your schedule still works on this Mac. If this keeps happening, "
                + "contact Curfew support.",
            tone: .warning,
            actionTitle: "Check again",
            identifier: "settings-retry-saved-account-connection"
        ) {
            accountEnrollment.reloadSavedEnrollment()
        }
    }
}

/// Progress and cancellation while sign-in runs in the browser.
struct AccountSignInProgressView: View {
    let accountEnrollment: AccountEnrollmentController

    var body: some View {
        SettingsActionRow(
            title: "Signing in",
            detail: "Waiting for secure sign-in and 2FA…",
            actionTitle: "Cancel sign-in",
            identifier: "settings-cancel-account-sign-in"
        ) {
            accountEnrollment.cancelSignIn()
        }
        if accountEnrollment.browserSignInURL != nil {
            SettingsActionRow(
                title: "Wrong browser profile?",
                detail: "Copy this temporary, private sign-in link and paste it into the "
                    + "profile that stores your passkey.",
                actionTitle: "Copy sign-in link",
                identifier: "settings-copy-account-sign-in-link",
                doneTitle: "Copied"
            ) {
                accountEnrollment.copyBrowserSignInLink()
            }
        }
    }
}

/// Opens the Curfew Account portal in the default browser.
struct AccountPortalLinkButton: View {
    var body: some View {
        SettingsActionRow(
            title: "Macs and remote control",
            detail: "Managed in your Curfew Account online.",
            actionTitle: "Manage devices"
        ) {
            NSWorkspace.shared.open(CurfewServiceEndpoints.current.accountPortal)
        }
    }
}
