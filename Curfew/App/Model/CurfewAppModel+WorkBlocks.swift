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
        workBlockAppEnforcer = enforcer
        workBlockBlockedPanel = panel
    }
}
