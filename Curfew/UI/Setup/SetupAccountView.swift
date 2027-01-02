import AppKit
import CurfewKit
import SwiftUI

/// What the opening asks: sign in, use this Mac only, or a license key that
/// unlocks Curfew Plus as soon as it is pasted.
struct SetupAccountView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let account: AccountEnrollmentController
    let isSignedIn: Bool
    let secondary: SetupAction?
    let primary: SetupAction?
    let onSignedIn: (AccountDeviceEnrollment) -> Void
    @State private var showsKey = false
    @State private var key = ""
    @FocusState private var keyFocused: Bool

    private var isSigningIn: Bool {
        switch account.state {
        case .signingIn, .connectingDevice: true
        default: false
        }
    }

    private var status: String? {
        if isSignedIn {
            return GettingStartedCopy.accountSignedIn
        }
        if case .failed = account.state {
            return GettingStartedCopy.accountFailed
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(GettingStartedCopy.openingTitle)
                .setupHeadline(size: metrics.opening)
                .frame(width: 350 * metrics.unit, alignment: .leading)
            HStack(spacing: GettingStartedLayout.spacing12) {
                SetupActionButtons(secondary: secondary, primary: primary)
            }
            .padding(.top, GettingStartedLayout.spacing24)
            below
                .frame(height: 64, alignment: .topLeading)
                .padding(.top, GettingStartedLayout.spacing24)
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: isSigningIn
                )
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: model.licenseGate.isPlusUnlocked
                )
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: status
                )
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: model.licenseActivation.error
                )
        }
        .background { GettingStartedWindowReader { account.presentationWindow = $0 } }
        .onChange(of: account.state) { _, state in accountChanged(to: state) }
    }

    /// The license key, or what is happening with the sign in. One place, so
    /// the buttons above it never move.
    @ViewBuilder private var below: some View {
        if isSigningIn {
            HStack(spacing: GettingStartedLayout.spacing8) {
                ProgressView().controlSize(.small)
                Button("Cancel") { account.cancelSignIn() }
                    .buttonStyle(GettingStartedSecondaryButtonStyle(compact: true))
                    .accessibilityLabel("Cancel sign in")
            }
        } else if let status {
            Text(status).sundownFont(.body, size: metrics.small)
        } else if model.licenseGate.isPlusUnlocked {
            GettingStartedStatus(text: GettingStartedCopy.licenseActive, done: true)
        } else if showsKey {
            keyField
        } else {
            Button {
                withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)) {
                    showsKey = true
                }
                keyFocused = true
            } label: {
                Label(GettingStartedCopy.haveLicenseKey, systemImage: "key")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sundownFont(.body, size: metrics.small)
            .foregroundStyle(GettingStartedPalette.quietInk)
        }
    }

    private var keyField: some View {
        VStack(alignment: .leading, spacing: GettingStartedLayout.spacing4) {
            TextField(GettingStartedCopy.licenseKeyPlaceholder, text: $key)
                .textFieldStyle(.plain)
                .sundownFont(.body, size: metrics.small)
                .padding(.horizontal, GettingStartedLayout.spacing12)
                .frame(width: 330 * metrics.unit, height: 34)
                .background(
                    GettingStartedPalette.ink.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: GettingStartedLayout.controlRadius)
                )
                .focused($keyFocused)
                .onSubmit { activate(showingErrors: true) }
                .onChange(of: key) { _, value in
                    // A pasted key arrives all at once; activate it without a
                    // button. Typing waits for Return.
                    if value.count > 40 {
                        activate(showingErrors: false)
                    }
                }
                .accessibilityLabel(GettingStartedCopy.licenseKeyPlaceholder)
            if let error = model.licenseActivation.error {
                Text(error).sundownFont(.body, size: metrics.small)
            }
        }
    }

    private func activate(showingErrors: Bool) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !model.isDemoSession else { return }
        model.licenseActivation.activateManually(trimmed)
        if !showingErrors, !model.licenseGate.isPlusUnlocked {
            // A half-pasted key is not a mistake yet.
            model.licenseActivation.cancel()
        }
    }

    private func accountChanged(to state: AccountEnrollmentUIState) {
        switch state {
        case .ready(let enrollment):
            onSignedIn(enrollment)
        case .finishDeviceConnection, .finishDeviceRegistration, .finishRecoverySetup,
             .saveRecoveryKey, .enterRecoveryKey:
            // The remaining account steps (a recovery key and the like) live
            // in Settings, which resumes from the saved checkpoint.
            model.settingsDestination = .account
            model.openSettings()
        default:
            break
        }
    }
}
