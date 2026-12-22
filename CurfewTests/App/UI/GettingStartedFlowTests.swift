import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import SwiftUI
import Testing

struct GettingStartedFlowTests {
    /// A flow walked to the permission screen with a weekly schedule.
    private func atPermissions() -> FirstRunFlow {
        var flow = FirstRunFlow()
        flow.begin()
        flow.advance()
        flow.chooseSchedule(.weeklySchedule)
        flow.advance()
        flow.advance()
        return flow
    }

    @Test("Setup signs in first, then welcomes, then asks one thing per screen")
    func stepsInOrder() {
        #expect(FirstRunStep.order == [
            .account, .welcome, .pitch, .schedule, .reflection, .sunrise, .permissions,
            .warnings, .optional, .integrations, .background, .ready
        ])
        // Saved progress keys off these raw values; they never move.
        #expect(FirstRunStep.schedule.rawValue == 0)
        #expect(FirstRunStep.permissions.rawValue == 1)
        #expect(FirstRunStep.ready.rawValue == 2)
        #expect(FirstRunStep.extras.rawValue == 3)
        #expect(FirstRunStep.welcome.rawValue == 4)
        #expect(FirstRunStep.optional.rawValue == 5)
    }

    @Test("Step headings are short and plain")
    func headings() {
        #expect(FirstRunStep.account.title == "Sign in to Curfew")
        #expect(FirstRunStep.welcome.title == "Curfew ends your work day.")
        #expect(FirstRunStep.pitch.title == "What Curfew does")
        #expect(FirstRunStep.schedule.title == "When should your day end?")
        #expect(FirstRunStep.reflection.title == "At curfew, a few questions.")
        #expect(FirstRunStep.sunrise.title == "When should your day start?")
        #expect(FirstRunStep.permissions.title == "Let Curfew lock this Mac.")
        #expect(FirstRunStep.warnings.title == "When should warnings start?")
        #expect(FirstRunStep.integrations.title == "Start work blocks from your tools")
        #expect(FirstRunStep.background.title == "Keep Curfew running")
        #expect(FirstRunStep.ready.title == "You're set.")
        for step in FirstRunStep.allCases {
            #expect(step.title != step.title.uppercased(), "\(step) is all caps")
        }
    }

    @Test("A fresh setup starts on the account screen; either button moves to the welcome")
    func accountFirst() {
        var flow = FirstRunFlow()
        #expect(flow.currentStep == .account)
        #expect(!flow.canGoBack)

        flow.leaveAccount()

        #expect(flow.currentStep == .welcome)
        flow.begin()
        #expect(flow.currentStep == .pitch)
        flow.advance()
        #expect(flow.currentStep == .schedule)
        #expect(flow.scheduleChoice == nil)
        #expect(!flow.canAdvance)
    }

    @Test("Continue cannot skip the question: only a schedule choice leaves it")
    func questionNeedsAChoice() {
        var flow = FirstRunFlow()
        flow.begin()
        flow.advance()
        flow.advance()
        #expect(flow.currentStep == .schedule)

        flow.chooseSchedule(.weeklySchedule)

        #expect(flow.scheduleChoice == .weeklySchedule)
        #expect(flow.currentStep == .reflection)
        flow.advance()
        #expect(flow.currentStep == .sunrise)
        flow.advance()
        #expect(flow.currentStep == .permissions)
    }

    @Test("No schedule yet is an explicit choice too")
    func noScheduleYetIsExplicit() {
        var flow = FirstRunFlow()
        flow.begin()
        flow.advance()
        flow.chooseSchedule(.remoteControlsOnly)
        #expect(flow.scheduleChoice == .remoteControlsOnly)
        #expect(flow.currentStep == .reflection)
    }

    @Test("The permission screen cannot continue without real Accessibility access")
    func permissionsGate() {
        var flow = atPermissions()
        #expect(!flow.canAdvance)

        flow.advance()
        #expect(flow.currentStep == .permissions)

        _ = flow.updateAccessibilityGranted(true)
        #expect(flow.canAdvance)
        flow.advance()
        #expect(flow.currentStep == .permissions, "only the model's commit leaves it")
        _ = flow.updateAccessibilityGranted(false)
        #expect(!flow.canAdvance)
    }

    @Test("A fresh grant moves setup on by itself, once")
    func grantWhileWaitingContinues() {
        var flow = atPermissions()
        let firstGrant = flow.updateAccessibilityGranted(true)
        #expect(firstGrant)
        let repeatGrant = flow.updateAccessibilityGranted(true)
        #expect(!repeatGrant)
    }

    @Test("Access that was already granted does not skip the permission screen by itself")
    func existingGrantDoesNotAutoContinue() {
        var flow = FirstRunFlow()
        let existingGrant = flow.updateAccessibilityGranted(true)
        #expect(!existingGrant)
        flow = atPermissions()
        _ = flow.updateAccessibilityGranted(true)
        #expect(flow.currentStep == .permissions)
        #expect(flow.canAdvance)
    }

    @Test("After the commit: warnings, the optional asks, tools, running, then the summary")
    func afterCommit() {
        var flow = atPermissions()
        #expect(flow.canGoBack)
        _ = flow.updateAccessibilityGranted(true)

        flow.markCommitted(offersOptional: true)

        #expect(flow.isCommitted)
        #expect(flow.currentStep == .warnings)
        #expect(!flow.canGoBack, "back never crosses the commit")
        flow.retreat()
        #expect(flow.currentStep == .warnings)
        flow.advance()
        #expect(flow.currentStep == .optional)
        #expect(flow.canGoBack)
        flow.advance()
        #expect(flow.currentStep == .integrations)
        flow.advance()
        #expect(flow.currentStep == .background)
        flow.retreat()
        #expect(flow.currentStep == .integrations)
        flow.advance()
        flow.advance()
        #expect(flow.currentStep == .ready)
        #expect(flow.isLastStep)
        flow.advance()
        #expect(flow.currentStep == .ready)
    }

    @Test("With nothing optional left to ask, the warnings lead straight to the tools")
    func optionalLeftOut() {
        var flow = atPermissions()
        _ = flow.updateAccessibilityGranted(true)
        flow.markCommitted(offersOptional: false)
        flow.advance()
        #expect(flow.currentStep == .integrations)
        flow.retreat()
        #expect(flow.currentStep == .warnings)
    }

    @Test("Back walks the questions in order and stops at what Curfew does")
    func backBeforeCommit() {
        var flow = atPermissions()
        flow.retreat()
        #expect(flow.currentStep == .sunrise)
        flow.retreat()
        #expect(flow.currentStep == .reflection)
        flow.retreat()
        #expect(flow.currentStep == .schedule)
        flow.retreat()
        #expect(flow.currentStep == .pitch)
        #expect(!flow.canGoBack, "the welcome's day plays once")
    }

    @Test("Progress round-trips so setup reopens at the step reached")
    func progressRoundTrip() {
        var flow = FirstRunFlow()
        flow.begin()
        flow.advance()
        flow.chooseSchedule(.remoteControlsOnly)
        flow.advance()

        let resumed = FirstRunFlow.resuming(flow.progress)

        #expect(resumed.currentStep == .sunrise)
        #expect(resumed.scheduleChoice == .remoteControlsOnly)
        #expect(!resumed.isCommitted)
    }

    @Test("Someone who left early comes back to the same screen")
    func resumingEarly() {
        var flow = FirstRunFlow()
        flow.begin()
        #expect(FirstRunFlow.resuming(flow.progress).currentStep == .pitch)
        #expect(FirstRunFlow.resuming(FirstRunFlow().progress).currentStep == .account)
    }

    @Test("Resuming never lands past the permission screen without a committed setup")
    func resumingCannotSkipCommit() {
        for step in [
            FirstRunStep.warnings,
            .optional,
            .integrations,
            .background,
            .ready,
            .extras
        ] {
            let resumed = FirstRunFlow.resuming(
                InitialSetupProgress(step: step.rawValue, usesWeeklySchedule: true)
            )
            #expect(resumed.currentStep == .permissions)
        }
        for step in [FirstRunStep.reflection, .sunrise, .permissions] {
            let unchosen = FirstRunFlow.resuming(
                InitialSetupProgress(step: step.rawValue, usesWeeklySchedule: nil)
            )
            #expect(unchosen.currentStep == .schedule)
        }
    }

    @Test("A committed setup left partway reopens on the screen left")
    func continuingAfterCommit() {
        var flow = atPermissions()
        _ = flow.updateAccessibilityGranted(true)
        flow.markCommitted(offersOptional: true)
        flow.advance()
        flow.advance()
        #expect(flow.progress.isUnfinishedAfterCommit)

        let resumed = FirstRunFlow.continuing(flow.progress, isAccessibilityGranted: true)

        #expect(resumed.currentStep == .integrations)
        #expect(resumed.isCommitted)
        #expect(!resumed.isReview)
        #expect(!FirstRunFlow().progress.isUnfinishedAfterCommit)
        let retired = FirstRunFlow.continuing(
            InitialSetupProgress(step: FirstRunStep.extras.rawValue), isAccessibilityGranted: true
        )
        #expect(retired.currentStep == .ready)
    }

    @Test("Reopening a finished setup shows the summary, or the permission when access was lost")
    func returningUser() {
        let healthy = FirstRunFlow.returningUser(isAccessibilityGranted: true)
        #expect(healthy.currentStep == .ready)
        #expect(healthy.isCommitted)
        #expect(healthy.isReview)
        #expect(!healthy.canGoBack)

        var lost = FirstRunFlow.returningUser(isAccessibilityGranted: false)
        #expect(lost.currentStep == .permissions)
        let regranted = lost.updateAccessibilityGranted(true)
        #expect(regranted)
        lost.markCommitted(offersOptional: true)
        #expect(lost.currentStep == .ready)
    }
}

struct SetupOptionalAskTests {
    @Test("The optional screen offers notifications, then the Curfew helper")
    func order() {
        #expect(SetupOptionalAsk.offered(
            notifications: .notAsked, helper: .notInstalled, showsHelper: true
        ) == [.notifications, .helper])
        #expect(GettingStartedCopy.optionalTitle(count: 2) == "Two more. Both optional.")
    }

    @Test("Anything already answered is not asked again")
    func answeredAsksAreLeftOut() {
        #expect(SetupOptionalAsk.offered(
            notifications: .allowed, helper: .notInstalled, showsHelper: true
        ) == [.helper])
        #expect(SetupOptionalAsk.offered(
            notifications: .off, helper: .installed, showsHelper: true
        ).isEmpty)
        #expect(SetupOptionalAsk.offered(
            notifications: .notAsked, helper: .notInstalled, showsHelper: false
        ) == [.notifications])
        #expect(GettingStartedCopy.optionalTitle(count: 1) == "One more. It's optional.")
    }

    @Test("A helper that failed or waits for approval is still offered")
    func unfinishedHelperIsOffered() {
        for status in [SetupHelperStatus.failed, .needsApproval, .installing] {
            #expect(SetupOptionalAsk.offered(
                notifications: .allowed, helper: status, showsHelper: true
            ) == [.helper])
        }
    }
}

struct SetupScheduleStepTests {
    private let draft = SetupScheduleDraft(
        lockMinutes: 18 * 60, unlockMinutes: 7 * 60, workingDays: [.monday]
    )

    @Test("The round buttons move a time by a quarter hour")
    func steps() {
        #expect(draft.adjusting(.curfew, by: 15).lockMinutes == 18 * 60 + 15)
        #expect(draft.adjusting(.unlock, by: -15).unlockMinutes == 6 * 60 + 45)
    }

    @Test("A time wraps past midnight")
    func wraps() {
        let late = SetupScheduleDraft(
            lockMinutes: 23 * 60 + 50, unlockMinutes: 7 * 60, workingDays: [.monday]
        )
        #expect(late.adjusting(.curfew, by: 15).lockMinutes == 5)
    }

    @Test("The day stays between one hour and twenty")
    func dayLengthIsBounded() {
        let short = SetupScheduleDraft(
            lockMinutes: 8 * 60, unlockMinutes: 7 * 60, workingDays: [.monday]
        )
        #expect(short.adjusting(.curfew, by: -15) == short)
        #expect(short.adjusting(.unlock, by: 15) == short)
        let long = SetupScheduleDraft(
            lockMinutes: 3 * 60, unlockMinutes: 7 * 60, workingDays: [.monday]
        )
        #expect(long.adjusting(.curfew, by: 15) == long)
    }
}

@MainActor
struct GettingStartedQuestionsPreviewTests {
    @Test("Compact questions preview stays bounded and embeds no AppKit text views")
    func compactPreviewStaysBoundedWithoutTextViews() {
        let prompts = [
            ReflectionPrompt(text: "What is today for?", kind: .text),
            ReflectionPrompt(text: "How ready do you feel?", kind: .rating, ratingMax: 5)
        ]
        let preview = GettingStartedQuestionsPreview(
            prompts: prompts,
            offLine: "No morning questions.",
            submitLabel: "Start the day",
            compact: true
        )
        let host = NSHostingView(rootView: preview)
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 84)
        host.layoutSubtreeIfNeeded()

        #expect(host.fittingSize.height <= 84)
        #expect(host.fittingSize.width <= 360)
        #expect(!containsTextView(host))
    }

    private func containsTextView(_ view: NSView) -> Bool {
        if view is NSTextView { return true }
        return view.subviews.contains(where: containsTextView)
    }
}
