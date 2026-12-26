@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct GettingStartedFlowTests {
    /// A flow walked to the permission screen with a weekly schedule.
    private func atPermissions() -> FirstRunFlow {
        var flow = FirstRunFlow()
        flow.leaveAccount()
        flow.chooseSchedule(.weeklySchedule)
        flow.advance()
        return flow
    }

    @Test("Setup opens on sign in, then asks one thing per screen")
    func stepsInOrder() {
        #expect(FirstRunStep.order == [
            .account, .schedule, .reflection, .permissions, .warnings, .background,
            .integrations, .ready
        ])
        #expect(Set(FirstRunStep.order) == Set(FirstRunStep.allCases))
        // Saved progress keys off these raw values; they never move.
        #expect(FirstRunStep.schedule.rawValue == 0)
        #expect(FirstRunStep.permissions.rawValue == 1)
        #expect(FirstRunStep.ready.rawValue == 2)
        #expect(FirstRunStep.account.rawValue == 6)
        #expect(FirstRunStep.reflection.rawValue == 8)
        #expect(FirstRunStep.warnings.rawValue == 10)
        #expect(FirstRunStep.integrations.rawValue == 11)
        #expect(FirstRunStep.background.rawValue == 12)
    }

    @Test(
        "Progress saved on a screen that is gone resumes on the one that replaced it",
        arguments: [
            (3, FirstRunStep.ready), // the old closing offer
            (4, .schedule), // the welcome
            (5, .background), // notifications and the helper
            (7, .schedule), // what Curfew does
            (9, .reflection) // the morning time and questions
        ]
    )
    func retiredScreens(saved: Int, step: FirstRunStep) {
        #expect(FirstRunStep.saved(saved) == step)
        #expect(FirstRunStep(rawValue: saved) == nil)
    }

    @Test("Progress no version ever saved is ignored")
    func unknownProgress() {
        #expect(FirstRunStep.saved(99) == nil)
        #expect(FirstRunFlow.resuming(InitialSetupProgress(step: 99)).currentStep == .account)
    }

    @Test("Step headings are short and plain")
    func headings() {
        #expect(FirstRunStep.account.title == "Curfew ends your work day.")
        #expect(FirstRunStep.schedule.title == "When should this Mac be locked?")
        #expect(FirstRunStep.reflection.title == "What should Curfew ask you?")
        #expect(FirstRunStep.permissions.title == "Let Curfew lock this Mac.")
        #expect(FirstRunStep.warnings.title == "When should warnings start?")
        #expect(FirstRunStep.background.title == "Stay locked after a restart.")
        #expect(FirstRunStep.integrations.title == "Start work blocks from your tools.")
        for step in FirstRunStep.allCases {
            #expect(step.title != step.title.uppercased(), "\(step) is all caps")
        }
    }

    @Test("A fresh setup starts on the opening; either button moves to the schedule")
    func accountFirst() {
        var flow = FirstRunFlow()
        #expect(flow.currentStep == .account)
        #expect(!flow.canGoBack)

        flow.leaveAccount()

        #expect(flow.currentStep == .schedule)
        #expect(flow.scheduleChoice == nil)
        #expect(!flow.canAdvance)
    }

    @Test("Continue cannot skip the question: only a schedule choice leaves it")
    func questionNeedsAChoice() {
        var flow = FirstRunFlow()
        flow.leaveAccount()
        flow.advance()
        #expect(flow.currentStep == .schedule)

        flow.chooseSchedule(.weeklySchedule)

        #expect(flow.scheduleChoice == .weeklySchedule)
        #expect(flow.currentStep == .reflection)
        flow.advance()
        #expect(flow.currentStep == .permissions)
    }

    @Test("No schedule yet is an explicit choice too")
    func noScheduleYetIsExplicit() {
        var flow = FirstRunFlow()
        flow.leaveAccount()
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

    @Test("After the commit: warnings, restarts, tools, then the summary")
    func afterCommit() {
        var flow = atPermissions()
        #expect(flow.canGoBack)
        _ = flow.updateAccessibilityGranted(true)

        flow.markCommitted()

        #expect(flow.isCommitted)
        #expect(flow.currentStep == .warnings)
        #expect(!flow.canGoBack, "back never crosses the commit")
        flow.retreat()
        #expect(flow.currentStep == .warnings)
        flow.advance()
        #expect(flow.currentStep == .background)
        #expect(flow.canGoBack)
        flow.advance()
        #expect(flow.currentStep == .integrations)
        flow.retreat()
        #expect(flow.currentStep == .background)
        flow.advance()
        flow.advance()
        #expect(flow.currentStep == .ready)
        flow.advance()
        #expect(flow.currentStep == .ready)
    }

    @Test("Back walks the questions in order, as far as the opening")
    func backBeforeCommit() {
        var flow = atPermissions()
        flow.retreat()
        #expect(flow.currentStep == .reflection)
        flow.retreat()
        #expect(flow.currentStep == .schedule)
        flow.retreat()
        #expect(flow.currentStep == .account)
        #expect(!flow.canGoBack)
    }

    @Test("Changing the times goes straight to the week, and never after the commit")
    func changingTheTimes() {
        var flow = atPermissions()
        flow.changeSchedule()
        #expect(flow.currentStep == .schedule)
        flow = atPermissions()
        _ = flow.updateAccessibilityGranted(true)
        flow.markCommitted()
        flow.changeSchedule()
        #expect(flow.currentStep == .warnings)
    }

    @Test("Progress round-trips so setup reopens at the step reached")
    func progressRoundTrip() {
        var flow = FirstRunFlow()
        flow.leaveAccount()
        flow.chooseSchedule(.remoteControlsOnly)
        flow.advance()

        let resumed = FirstRunFlow.resuming(flow.progress)

        #expect(resumed.currentStep == .permissions)
        #expect(resumed.scheduleChoice == .remoteControlsOnly)
        #expect(!resumed.isCommitted)
    }

    @Test("Someone who left early comes back to the same screen")
    func resumingEarly() {
        var flow = FirstRunFlow()
        flow.leaveAccount()
        #expect(FirstRunFlow.resuming(flow.progress).currentStep == .schedule)
        #expect(FirstRunFlow.resuming(FirstRunFlow().progress).currentStep == .account)
    }

    @Test("Progress saved by an earlier version still decodes")
    func earlierProgressDecodes() throws {
        let saved = Data(#"{"step":9,"usesWeeklySchedule":true,"offersOptional":true}"#.utf8)
        let progress = try JSONDecoder().decode(InitialSetupProgress.self, from: saved)
        let flow = FirstRunFlow.resuming(progress)
        #expect(flow.currentStep == .reflection)
        #expect(flow.scheduleChoice == .weeklySchedule)
    }

    @Test("Resuming never lands past the permission screen without a committed setup")
    func resumingCannotSkipCommit() {
        for step in [FirstRunStep.warnings, .background, .integrations, .ready] {
            let resumed = FirstRunFlow.resuming(
                InitialSetupProgress(step: step.rawValue, usesWeeklySchedule: true)
            )
            #expect(resumed.currentStep == .permissions)
        }
        for step in [FirstRunStep.reflection, .permissions] {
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
        flow.markCommitted()
        flow.advance()
        flow.advance()
        #expect(flow.progress.isUnfinishedAfterCommit)

        let resumed = FirstRunFlow.continuing(flow.progress, isAccessibilityGranted: true)

        #expect(resumed.currentStep == .integrations)
        #expect(resumed.isCommitted)
        #expect(!resumed.isReview)
        #expect(!FirstRunFlow().progress.isUnfinishedAfterCommit)
        // The old notifications and helper screen, saved by an earlier version.
        let earlier = InitialSetupProgress(step: 5)
        #expect(earlier.isUnfinishedAfterCommit)
        #expect(FirstRunFlow.continuing(earlier, isAccessibilityGranted: true)
            .currentStep == .background)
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
        #expect(!lost.canGoBack)
        let regranted = lost.updateAccessibilityGranted(true)
        #expect(regranted)
        lost.markCommitted()
        #expect(lost.currentStep == .ready)
    }
}
