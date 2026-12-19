import CurfewKit
import SwiftUI

/// What each screen puts in the scaffold's four places.
extension GettingStartedView {
    var headline: String? {
        switch scene {
        case .welcome:
            switch introPhase {
            case .title, .settled: nil
            case .caption(let index): GettingStartedCopy.introCaptions[index]
            case .rest: GettingStartedCopy.welcomeTitle
            }
        case .optional: GettingStartedCopy.optionalTitle(count: optionalAsks.count)
        default: flow.currentStep.title
        }
    }

    var wordmark: SetupWordmark {
        switch scene {
        case .welcome: introPhase == .title ? .title : .mark
        default: .hidden
        }
    }

    /// Back, when this screen has one. It never crosses the commit.
    private var back: SetupAction? {
        flow.canGoBack ? SetupAction(title: GettingStartedCopy.back) { change { flow.retreat() } }
            : nil
    }

    private var continueAction: SetupAction {
        SetupAction(title: "Continue") { change { flow.advance() } }
    }

    /// The quieter button, to the left of the main one.
    var secondaryAction: SetupAction? {
        switch scene {
        case .account:
            isSignedIn ? nil : SetupAction(
                title: GettingStartedCopy.useLocally,
                hint: GettingStartedCopy.useLocallyHint,
                perform: leaveAccount
            )
        case .welcome:
            if introPhase == .rest {
                SetupAction(title: GettingStartedCopy.watchAgain, perform: playIntro)
            } else {
                SetupAction(title: GettingStartedCopy.skipIntro) { change { flow.begin() } }
            }
        case .schedule:
            SetupAction(
                title: GettingStartedCopy.noScheduleYet,
                hint: GettingStartedCopy.noScheduleYetHint
            ) { change { flow.chooseSchedule(.remoteControlsOnly) } }
        case .ready:
            SetupAction(
                title: GettingStartedCopy.previewLock,
                hint: "Shows the lock for a few seconds. Nothing locks.",
                perform: previewLock
            )
        case .pitch, .reflection, .sunrise, .permissions, .optional, .integrations,
             .background:
            back
        case .warnings, .extras:
            nil
        }
    }

    /// The main button. It is in the same place on every screen.
    var primaryAction: SetupAction? {
        switch scene {
        case .account:
            if isSignedIn {
                SetupAction(title: "Continue", perform: leaveAccount)
            } else {
                SetupAction(
                    title: GettingStartedCopy.signIn,
                    isEnabled: !isSigningIn,
                    hint: GettingStartedCopy.accountLine,
                    perform: signIn
                )
            }
        case .welcome:
            if introPhase == .rest {
                SetupAction(title: GettingStartedCopy.begin) { change { flow.begin() } }
            } else {
                nil
            }
        case .schedule:
            SetupAction(
                title: GettingStartedCopy.useSchedule,
                isEnabled: draftBinding.wrappedValue.hasNights
            ) {
                model.applySetupSchedule(draftBinding.wrappedValue)
                change { flow.chooseSchedule(.weeklySchedule) }
            }
        case .sunrise:
            SetupAction(title: "Continue") {
                model.applySetupSchedule(draftBinding.wrappedValue)
                change { flow.advance() }
            }
        case .permissions:
            if flow.isAccessibilityGranted {
                SetupAction(title: flow.isReview ? "Done" : "Continue", isEnabled: !movingOn) {
                    continueFromPermissions()
                }
            } else {
                SetupAction(
                    title: GettingStartedCopy.openSystemSettings,
                    hint: "Opens Accessibility with Curfew ready to drag into the list.",
                    perform: openAccessibility
                )
            }
        case .background:
            SetupAction(title: "Continue") {
                model.setOpensAtLogin(opensAtLogin)
                model.setMenuBarIconVisible(showsMenuBarIcon)
                change { flow.advance() }
            }
        case .ready, .extras:
            if flow.isReview {
                SetupAction(title: "Done") { model.dismissGettingStarted() }
            } else {
                SetupAction(title: GettingStartedCopy.openCurfew) { model.finishGettingStarted() }
            }
        case .pitch, .reflection, .warnings, .optional, .integrations:
            continueAction
        }
    }

    @ViewBuilder
    var content: some View {
        switch scene {
        case .account:
            if let account {
                GettingStartedAccountContent(
                    account: account, isSignedIn: isSignedIn, onSignedIn: accountSignedIn
                )
            }
        case .welcome:
            GettingStartedWelcomeContent(isRest: introPhase == .rest)
        case .pitch:
            GettingStartedPitchContent()
        case .schedule:
            GettingStartedScheduleContent(draft: draftBinding)
        case .reflection:
            GettingStartedReflectionContent()
        case .sunrise:
            GettingStartedSunriseContent(draft: draftBinding)
        case .permissions:
            GettingStartedPermissionContent(
                granted: flow.isAccessibilityGranted, waiting: waitingForAccess
            )
        case .warnings:
            GettingStartedWarningsContent()
        case .optional:
            GettingStartedOptionalContent(
                asks: optionalAsks,
                notificationStatus: notificationStatus,
                helperStatus: helperStatus,
                onAllowNotifications: requestNotifications,
                onInstallHelper: installHelper,
                onApproveHelper: approveHelper
            )
        case .integrations:
            GettingStartedIntegrationsContent()
        case .background:
            GettingStartedBackgroundContent(
                opensAtLogin: $opensAtLogin, showsMenuBarIcon: $showsMenuBarIcon
            )
        case .ready, .extras:
            GettingStartedReadyContent(
                readyLine: GettingStartedCopy.readyLine(
                    curfew: model.nextCurfew(after: now(), usesWeeklySchedule: usesWeeklySchedule),
                    now: now()
                ),
                helperNote: model.helperAbsenceNote
            )
        }
    }
}

// MARK: Account

extension GettingStartedView {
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

    /// On to the welcome, which plays its day.
    func leaveAccount() {
        guard flow.currentStep == .account else { return }
        change { flow.leaveAccount() }
        playIntro()
    }
}
