import AppKit
import CurfewKit

/// Checks that the lock panels are what the person sees, and recovers when they
/// are not.
///
/// `NSWindow.isVisible` stays `true` for a panel that macOS left on another
/// Space, so a full-screen app could otherwise stay usable through the whole
/// lock. While engaged, this checks on every tick, after each Space, app,
/// window or display change, and twice a second until a gap is closed. All
/// system effects are injected so tests never read or change the real desktop.
@MainActor
final class LockoutCoverageMonitor {
    struct Facts {
        var mode: FullScreenLockoutMode
        /// The password screen, another user's session or the screen saver owns
        /// the displays. Those already keep the person out, and recovery would
        /// fight the password prompt.
        var isDisplayOwnedBySystem: Bool
        var panels: [CGDirectDisplayID: NSWindow]
    }

    struct System {
        var uptime: @MainActor () -> TimeInterval
        var frontmostPID: @MainActor () -> pid_t?
        var secondsSinceLastInput: @MainActor () -> TimeInterval
        var displays: @MainActor ([CGDirectDisplayID: NSWindow]) -> [DisplayCoverageSnapshot]
        var addWindowList: @MainActor (
            [DisplayCoverageSnapshot], [CGDirectDisplayID: NSWindow]
        ) -> [DisplayCoverageSnapshot]
        var reattach: @MainActor (NSWindow) -> Void
        var exitApp: @MainActor (pid_t) -> Void
        var sleepDisplays: @MainActor () -> Void
        var schedule: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void
    }

    private let system: System
    private let facts: @MainActor () -> Facts?
    private let onDecision: @MainActor (LockoutCoverageDecision) -> Void
    private let workspaceCenter: NotificationCenter
    private var evaluator = LockoutCoverageEvaluator()
    private var observers: [NSObjectProtocol] = []
    private var pendingCheck: CoverageCheckTrigger?
    private var generation = 0
    private(set) var isEngaged = false

    /// - Parameters:
    ///   - facts: Current lock state, or `nil` once the lock is gone.
    ///   - onDecision: Called after every check that read the window list.
    init(
        system: System = .live,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        facts: @escaping @MainActor () -> Facts?,
        onDecision: @escaping @MainActor (LockoutCoverageDecision) -> Void = { _ in }
    ) {
        self.system = system
        self.workspaceCenter = workspaceCenter
        self.facts = facts
        self.onDecision = onDecision
    }

    /// Called on every tick while the lock is enforced.
    func engage() {
        guard !isEngaged else {
            check(.tick)
            return
        }
        isEngaged = true
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ] {
            observers.append(workspaceCenter.addObserver(
                forName: name, object: nil, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.environmentChanged() }
            })
        }
        environmentChanged()
    }

    func release() {
        guard isEngaged else { return }
        isEngaged = false
        for observer in observers {
            workspaceCenter.removeObserver(observer)
        }
        observers.removeAll()
        // Invalidates any check already scheduled for this lock.
        generation += 1
        pendingCheck = nil
        evaluator = LockoutCoverageEvaluator()
    }

    /// Schedules one check shortly after a Space, app, window or display change.
    func environmentChanged() {
        scheduleCheck(.change, after: CoverageVerificationBudget.changeDebounce)
    }

    private func scheduleCheck(_ trigger: CoverageCheckTrigger, after delay: TimeInterval) {
        guard isEngaged, pendingCheck == nil else { return }
        pendingCheck = trigger
        let scheduled = generation
        system.schedule(delay) { [weak self] in
            guard let self, generation == scheduled else { return }
            pendingCheck = nil
            check(trigger)
        }
    }

    private func check(_ trigger: CoverageCheckTrigger) {
        guard isEngaged, let facts = facts() else { return }
        guard !facts.isDisplayOwnedBySystem else {
            evaluator = LockoutCoverageEvaluator()
            return
        }
        var input = LockoutCoverageInput(
            uptime: system.uptime(),
            trigger: trigger,
            mode: facts.mode,
            ownPID: ProcessInfo.processInfo.processIdentifier,
            frontmostPID: system.frontmostPID(),
            secondsSinceLastInput: system.secondsSinceLastInput(),
            displays: system.displays(facts.panels)
        )
        guard evaluator.needsAudit(input) else { return }
        input.displays = system.addWindowList(input.displays, facts.panels)
        let decision = evaluator.evaluate(input)
        onDecision(decision)
        guard !decision.isCovered else { return }
        for action in decision.actions {
            perform(action, panels: facts.panels)
        }
        scheduleCheck(.recovery, after: CoverageVerificationBudget.recoveryInterval)
    }

    private func perform(_ action: LockoutCoverageAction, panels: [CGDirectDisplayID: NSWindow]) {
        switch action {
        case .reattachPanels(let displayIDs):
            for displayID in displayIDs {
                panels[displayID].map(system.reattach)
            }
        case .exitApp(let pid, _):
            system.exitApp(pid)
        case .sleepDisplays:
            system.sleepDisplays()
        }
    }
}
