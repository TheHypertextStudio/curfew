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
        let judge = WorkBlockJudge(
            safety: workBlockSafetySet,
            model: FoundationModelsWorkBlockJudge.make()
        )
        let enforcer = WorkBlockAppEnforcer(
            system: .live(
                showBlocked: { panel.show(bundleID: $0, kind: $1, verdict: $2) },
                profileFocus: { (try? BrowserNativeStore().profileFocus()) ?? [] }
            ),
            policy: { [weak self] in
                guard let self else { return WorkBlockAppPolicy(
                    block: nil,
                    safety: .init(ownBundleID: nil)
                ) }
                return WorkBlockAppPolicy(
                    block: workBlocks.currentPolicy(at: Date()),
                    safety: workBlockSafetySet,
                    requiresChromeExtension: BrowserExtensionListing.showsChromeSettings(
                        setupIsComplete: taskBrowserEnforcement.settings.setupIsComplete
                    )
                )
            },
            auditLog: auditLog,
            judge: { change, policy in
                await judge.verdict(for: change, input: WorkBlockJudgeInput(policy: policy))
            }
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
        let heartbeat = WorkBlockHeartbeat()
        let breakGlass = BreakGlassStore()
        let tick = { [weak self] in
            guard let self else { return }
            let now = Date()
            workBlocks.drain(inbox, at: now)
            workBlocks.honorBreakGlass(breakGlass.activeRelease(now: now))
            // The helper relaunches Curfew when this goes stale during a block.
            if workBlocks.currentPolicy(at: now) != nil { heartbeat.touch(at: now) }
            browserNativeRuntime.refreshWorkBlockPolicy(at: now)
        }
        tick()
        workBlockInboxTask?.cancel()
        workBlockInboxTask = Task {
            let clock = ContinuousClock()
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: .seconds(1), tolerance: .milliseconds(200))
                } catch {
                    break
                }
                tick()
            }
        }
        let endpoint = WorkBlockEndpointServer(coordinator: workBlocks)
        endpoint.start()
        workBlockEndpoint = endpoint
        let plugins = WorkBlockPluginHost { [weak self] event in
            self?.workBlocks.applyProviderEvent(event) ?? false
        }
        plugins.start()
        workBlockPluginHost = plugins
    }

    func stopWorkBlockTriggers() {
        workBlockInboxTask?.cancel()
        workBlockInboxTask = nil
        workBlockEndpoint?.stop()
        workBlockEndpoint = nil
        workBlockPluginHost?.stop()
        workBlockPluginHost = nil
    }
}
