import CurfewKit
import Foundation

@MainActor
extension CurfewAppModel {
    var workBlocks: WorkBlockCoordinator {
        browserNativeRuntime.workBlocks
    }

    /// The apps no block may hide: Curfew, Finder, System Settings, the
    /// protected-work terminals and the chosen password manager.
    var workBlockSafetySet: WorkBlockSafetySet {
        WorkBlockSafetySet(
            ownBundleID: Bundle.main.bundleIdentifier,
            terminalBundleIDs: settings.protectedWork.protectedBundleIdentifiers,
            passwordManagerBundleID: workBlocks.passwordManagerBundleID
        )
    }

    /// Created on first use so Settings can offer the calendar before
    /// enforcement starts; it never asks for access until a calendar is picked.
    var workBlockCalendar: WorkBlockCalendarTrigger {
        if let workBlockCalendarTrigger { return workBlockCalendarTrigger }
        let trigger = WorkBlockCalendarTrigger(
            coordinator: workBlocks,
            source: SystemWorkBlockCalendarSource()
        )
        workBlockCalendarTrigger = trigger
        return trigger
    }

    func startWorkBlockAppEnforcement() {
        guard workBlockAppEnforcer == nil, !isDemoSession,
              !RuntimeEnvironment.isUnitTestHost, !RuntimeEnvironment.isDemoFixture else { return }
        let panel = WorkBlockBlockedPanel(coordinator: workBlocks)
        let enforcer = WorkBlockAppEnforcer(
            system: .live(
                showBlocked: { panel.show(bundleID: $0, kind: $1) },
                profileFocus: { (try? BrowserNativeStore().profileFocus()) ?? [] }
            ),
            policy: { [weak self] in
                guard let self else { return WorkBlockAppPolicy(
                    block: nil,
                    safety: .init(ownBundleID: nil)
                ) }
                return WorkBlockAppPolicy(
                    block: workBlocks.currentPolicy(at: Date()),
                    safety: workBlockSafetySet
                )
            },
            auditLog: auditLog
        )
        enforcer.start()
        workBlockCalendar.start()
        startWorkBlockTriggers()
        workBlockAppEnforcer = enforcer
        workBlockBlockedPanel = panel
    }

    /// Answers `curfew-ctl block start` and `curfew_start_work_block` within a
    /// second, and opens the loopback endpoint for other scripts.
    private func startWorkBlockTriggers() {
        let inbox = WorkBlockInbox()
        workBlocks.drain(inbox, at: Date())
        workBlockInboxTimer = Timer
            .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.workBlocks.drain(inbox, at: Date()) }
            }
        let endpoint = WorkBlockEndpointServer(coordinator: workBlocks)
        endpoint.start()
        workBlockEndpoint = endpoint
    }

    func stopWorkBlockTriggers() {
        workBlockInboxTimer?.invalidate()
        workBlockInboxTimer = nil
        workBlockEndpoint?.stop()
        workBlockEndpoint = nil
    }
}
