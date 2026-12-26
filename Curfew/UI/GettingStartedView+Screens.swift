import CurfewKit
import SwiftUI

/// What each screen puts in its places.
extension GettingStartedView {
    var headline: String {
        switch flow.currentStep {
        // The opening writes its own on the wall.
        case .account: ""
        case .ready: GettingStartedCopy.readyLine(curfew: nextCurfew, now: now())
        default: flow.currentStep.title
        }
    }

    /// Back, when this screen has one. It never crosses the commit.
    var backAction: SetupAction? {
        guard flow.canGoBack else { return nil }
        return SetupAction(title: GettingStartedCopy.back) { change { flow.retreat() } }
    }

    private var continueAction: SetupAction {
        SetupAction(title: GettingStartedCopy.next) { change { flow.advance() } }
    }

    /// The quieter button, to the left of the main one.
    var secondaryAction: SetupAction? {
        switch flow.currentStep {
        case .schedule:
            SetupAction(
                title: GettingStartedCopy.noScheduleYet,
                hint: GettingStartedCopy.noScheduleYetHint
            ) { change { flow.chooseSchedule(.remoteControlsOnly) } }
        case .ready:
            SetupAction(
                title: GettingStartedCopy.previewLock,
                hint: GettingStartedCopy.previewLockHint,
                perform: previewLock
            )
        case .account, .reflection, .permissions, .warnings, .background, .integrations:
            nil
        }
    }

    /// The main button. It is in the same place on every screen.
    var primaryAction: SetupAction? {
        switch flow.currentStep {
        case .account:
            nil
        case .schedule:
            SetupAction(
                title: GettingStartedCopy.useSchedule,
                isEnabled: draftBinding.wrappedValue.hasNights
            ) {
                model.applySetupSchedule(draftBinding.wrappedValue)
                change { flow.chooseSchedule(.weeklySchedule) }
            }
        case .permissions:
            permissionAction
        case .background:
            SetupAction(title: GettingStartedCopy.next) {
                model.setOpensAtLogin(opensAtLogin)
                model.setMenuBarIconVisible(showsMenuBarIcon)
                change { flow.advance() }
            }
        case .ready:
            if flow.isReview {
                SetupAction(title: GettingStartedCopy.done) { model.dismissGettingStarted() }
            } else {
                SetupAction(title: GettingStartedCopy.openCurfew) { model.finishGettingStarted() }
            }
        case .reflection, .warnings, .integrations:
            continueAction
        }
    }

    private var permissionAction: SetupAction {
        guard flow.isAccessibilityGranted else {
            return SetupAction(
                title: GettingStartedCopy.openSystemSettings,
                hint: GettingStartedCopy.openSystemSettingsHint,
                perform: openAccessibility
            )
        }
        return SetupAction(
            title: flow.isReview ? GettingStartedCopy.done : GettingStartedCopy.next,
            isEnabled: !movingOn
        ) {
            continueFromPermissions()
        }
    }

    @ViewBuilder
    var content: some View {
        switch flow.currentStep {
        case .account:
            EmptyView()
        case .schedule:
            // Ends where the week above and the buttons below end.
            SetupPatternChips(draft: draftBinding)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .reflection:
            SetupQuestionsContent(gate: $questionGate)
        case .permissions:
            SetupPermissionContent(
                granted: flow.isAccessibilityGranted, waiting: waitingForAccess
            )
        case .warnings:
            SetupWarningsContent(
                notificationStatus: notificationStatus, onAllowNotifications: requestNotifications
            )
        case .background:
            SetupBackgroundContent(
                showsHelper: model.featureFlags.privilegedHelperEnabled,
                helperStatus: helperStatus,
                onInstallHelper: installHelper,
                onApproveHelper: approveHelper,
                opensAtLogin: $opensAtLogin,
                showsMenuBarIcon: $showsMenuBarIcon
            )
        case .integrations:
            SetupToolsContent()
        case .ready:
            SetupReadyContent(unlock: nextUnlock, helperNote: model.helperAbsenceNote)
        }
    }
}

// MARK: Account

extension GettingStartedView {
    /// The opening's choices: the heading, both buttons and the license key.
    @ViewBuilder var accountChoices: some View {
        if let account {
            SetupAccountView(
                account: account,
                isSignedIn: isSignedIn,
                secondary: isSignedIn ? nil : SetupAction(
                    title: GettingStartedCopy.useLocally,
                    hint: GettingStartedCopy.useLocallyHint,
                    perform: leaveAccount
                ),
                primary: isSignedIn
                    ? SetupAction(title: GettingStartedCopy.next, perform: leaveAccount)
                    : SetupAction(
                        title: GettingStartedCopy.signIn,
                        isEnabled: !isSigningIn,
                        hint: GettingStartedCopy.accountLine,
                        perform: signIn
                    ),
                onSignedIn: accountSignedIn
            )
        }
    }

    var isSignedIn: Bool {
        if signedIn || model.settings.accountSync.isEnrolled {
            return true
        }
        if case .ready = account?.state {
            return true
        }
        return false
    }

    var isSigningIn: Bool {
        switch account?.state {
        case .signingIn, .connectingDevice: true
        default: false
        }
    }

    func signIn() {
        guard !model.isDemoSession, let account else { return }
        Task { await account.signIn() }
    }

    /// The account is ready. Its schedule replaces the defaults the questions
    /// would otherwise start from, and setup moves on by itself.
    func accountSignedIn(_ enrollment: AccountDeviceEnrollment) {
        model.settings.accountSync.enrollment = enrollment
        signedIn = true
        draft = nil
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(animates ? 1.2 : 0))
            leaveAccount()
        }
    }
}
