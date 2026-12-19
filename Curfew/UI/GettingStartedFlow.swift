import Foundation

/// An explicit choice about automatic lockouts, distinct from editing the
/// proposed schedule and from authorizing remote fixed-duration controls.
enum AutomaticScheduleChoice: Equatable {
    case weeklySchedule
    case remoteControlsOnly
}

/// Persisted cursor so setup reopens on the step the person reached.
///
/// Saved before and after setup is committed. Before, it can never carry a
/// person past the permission screen; after, it brings them back to the screen
/// they left until they open Curfew from the last one.
struct InitialSetupProgress: Codable, Equatable {
    var step: Int
    var usesWeeklySchedule: Bool?
    /// Whether the optional asks screen has anything to ask. Only saved once
    /// setup is committed.
    var offersOptional: Bool?

    /// A committed setup the person has not finished walking through.
    var isUnfinishedAfterCommit: Bool {
        FirstRunStep(rawValue: step).map(FirstRunStep.afterCommit.contains) ?? false
    }
}

/// Cursor through first-run setup.
///
/// A plain value type so the whole flow is unit tested without a run loop.
/// The order is ``FirstRunStep/order``. The schedule choice is always an
/// explicit press (`chooseSchedule`), and the permission screen is a hard gate
/// on *real* Accessibility trust; setup is committed (enforcement armed) only
/// by the model, after which `markCommitted` moves the cursor on and going back
/// never crosses the commit again.
struct FirstRunFlow: Equatable {
    private(set) var currentStep: FirstRunStep = .account
    /// Opening the editor is not consent. A choice is required before setup
    /// leaves the question or arms enforcement.
    private(set) var scheduleChoice: AutomaticScheduleChoice?
    /// Live Accessibility trust, synced by the view from the model.
    private(set) var isAccessibilityGranted = false
    /// Whether setup has been completed and enforcement armed.
    private(set) var isCommitted = false
    /// Reopened after setup was already completed and walked through.
    private(set) var isReview = false
    /// Whether the optional asks screen is shown after the warnings.
    private(set) var offersOptional = false

    var canAdvance: Bool {
        switch currentStep {
        case .schedule: scheduleChoice != nil
        case .permissions: isAccessibilityGranted
        case .ready, .extras: false
        default: true
        }
    }

    /// Back never crosses the commit and never returns to the account or the
    /// welcome, whose day plays once.
    var canGoBack: Bool {
        guard !isReview else { return false }
        return previousStep != nil
    }

    var isLastStep: Bool {
        currentStep == .ready || currentStep == .extras
    }

    var usesWeeklySchedule: Bool {
        scheduleChoice == .weeklySchedule
    }

    var progress: InitialSetupProgress {
        InitialSetupProgress(
            step: currentStep.rawValue,
            usesWeeklySchedule: scheduleChoice.map { $0 == .weeklySchedule },
            offersOptional: isCommitted ? offersOptional : nil
        )
    }

    /// The screens this flow shows, in order: the optional asks are left out
    /// when there is nothing to ask.
    private var steps: [FirstRunStep] {
        FirstRunStep.order.filter { $0 != .optional || offersOptional }
    }

    private var previousStep: FirstRunStep? {
        let firstAllowed: FirstRunStep = isCommitted ? .warnings : .pitch
        guard let index = steps.firstIndex(of: currentStep),
              index > 0,
              let floor = steps.firstIndex(of: firstAllowed),
              index - 1 >= floor,
              !(isCommitted && currentStep == .warnings)
        else { return nil }
        return steps[index - 1]
    }

    /// The account screen's buttons, whichever was pressed: on to the welcome.
    mutating func leaveAccount() {
        guard currentStep == .account else { return }
        currentStep = .welcome
    }

    /// The welcome's button: on to what Curfew does. Nothing is chosen yet.
    mutating func begin() {
        if currentStep == .account {
            currentStep = .welcome
        }
        guard currentStep == .welcome else { return }
        currentStep = .pitch
    }

    /// The explicit schedule choice. Both the primary button and the small
    /// "no schedule yet" link call this, and both move on in the same press.
    mutating func chooseSchedule(_ choice: AutomaticScheduleChoice) {
        scheduleChoice = choice
        if currentStep.position <= FirstRunStep.schedule.position {
            currentStep = .reflection
        }
    }

    /// Syncs live trust. Returns `true` exactly when a fresh grant arrives
    /// while the permission screen is waiting for it, which is the only time
    /// setup moves on by itself. Access that was already there waits for
    /// Continue. Revoked trust re-closes the gate.
    @discardableResult
    mutating func updateAccessibilityGranted(_ granted: Bool) -> Bool {
        let wasGranted = isAccessibilityGranted
        isAccessibilityGranted = granted
        return granted && !wasGranted && currentStep == .permissions
    }

    /// Called once the model has completed setup (or, for a returning
    /// person, once access is back). The warnings come next; a review goes
    /// straight to the summary.
    mutating func markCommitted(offersOptional: Bool = false) {
        isCommitted = true
        self.offersOptional = offersOptional
        if currentStep.position <= FirstRunStep.permissions.position {
            currentStep = isReview ? .ready : .warnings
        }
    }

    /// Continue. Moves to the next screen when this one allows it. The
    /// question moves on only through `chooseSchedule`, the permission screen
    /// only through the model's commit, and the last screen not at all.
    mutating func advance() {
        guard canAdvance, currentStep != .schedule, currentStep != .permissions,
              let index = steps.firstIndex(of: currentStep),
              index + 1 < steps.count
        else { return }
        currentStep = steps[index + 1]
    }

    mutating func retreat() {
        guard canGoBack, let previous = previousStep else { return }
        currentStep = previous
    }

    /// Restores saved progress before setup is committed. The furthest a
    /// person can land is the permission screen, and past the question only
    /// with a recorded schedule choice.
    static func resuming(_ progress: InitialSetupProgress) -> FirstRunFlow {
        var flow = FirstRunFlow()
        guard let step = FirstRunStep(rawValue: progress.step), step != .account else {
            return flow
        }
        let capped = step.position > FirstRunStep.permissions.position ? .permissions : step
        guard capped.position > FirstRunStep.schedule.position else {
            flow.currentStep = capped
            return flow
        }
        guard let weekly = progress.usesWeeklySchedule else {
            flow.currentStep = .schedule
            return flow
        }
        flow.scheduleChoice = weekly ? .weeklySchedule : .remoteControlsOnly
        flow.currentStep = capped
        return flow
    }

    /// Restores a committed setup the person left partway through, on the
    /// screen they left.
    static func continuing(
        _ progress: InitialSetupProgress, isAccessibilityGranted: Bool
    ) -> FirstRunFlow {
        var flow = FirstRunFlow()
        flow.scheduleChoice = progress.usesWeeklySchedule == false
            ? .remoteControlsOnly : .weeklySchedule
        flow.isAccessibilityGranted = isAccessibilityGranted
        flow.isCommitted = true
        flow.offersOptional = progress.offersOptional ?? false
        let step = FirstRunStep(rawValue: progress.step) ?? .ready
        flow.currentStep = step == .extras || (step == .optional && !flow.offersOptional)
            ? (step == .extras ? .ready : .integrations)
            : step
        return flow
    }

    /// Setup reopened after it was completed: the summary, or the permission
    /// screen when Accessibility has since been lost.
    static func returningUser(isAccessibilityGranted: Bool) -> FirstRunFlow {
        var flow = FirstRunFlow()
        flow.isReview = true
        flow.scheduleChoice = .weeklySchedule
        if isAccessibilityGranted {
            flow.isAccessibilityGranted = true
            flow.isCommitted = true
            flow.currentStep = .ready
        } else {
            flow.currentStep = .permissions
        }
        return flow
    }
}
