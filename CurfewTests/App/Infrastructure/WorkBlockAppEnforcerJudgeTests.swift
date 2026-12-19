@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
private final class JudgeWorkspace {
    var frontmost: (bundleID: String, pid: pid_t)?
    var windowTitle: String?
    var hidden: [pid_t] = []
    var verdicts: [WorkBlockVerdict?] = []

    func system() -> WorkBlockAppEnforcer.System {
        WorkBlockAppEnforcer.System(
            frontmost: { [unowned self] in frontmost },
            hide: { [unowned self] pid in
                hidden.append(pid)
                frontmost = nil
                return true
            },
            activate: { _ in },
            terminate: { _ in },
            showBlocked: { [unowned self] _, _, verdict in verdicts.append(verdict) },
            profileFocus: { [] },
            minimizeFrontWindow: { _ in true },
            describe: { [unowned self] _ in ("Notion", windowTitle) }
        )
    }
}

@MainActor
private final class JudgeRecorder {
    var changes: [EnvironmentChange] = []
    var decision: WorkBlockVerdict.Decision

    init(_ decision: WorkBlockVerdict.Decision) {
        self.decision = decision
    }

    func judge() -> WorkBlockAppEnforcer.Judge {
        { [self] change, _ in
            changes.append(change)
            return WorkBlockVerdict(
                decision: decision,
                reason: "Not part of: Snorkel",
                cacheScope: .exact,
                decidedBy: .model
            )
        }
    }
}

@MainActor
struct WorkBlockAppEnforcerJudgeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// One block for the whole test, as the coordinator keeps it, so the
    /// judge's answers stay attached to it.
    private let fixedPolicy: WorkBlockAppPolicy

    init() {
        self.fixedPolicy = Self.makePolicy(at: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func policy() -> WorkBlockAppPolicy {
        fixedPolicy
    }

    private static func makePolicy(at now: Date) -> WorkBlockAppPolicy {
        var engine = WorkBlockEngine()
        engine.submit(WorkBlockObservation(
            source: .docket, key: "s", title: "Snorkel", start: now, plannedEnd: nil,
            allowList: .init(applicationBundleIDs: ["com.apple.dt.Xcode"]), observedAt: now
        ))
        return WorkBlockAppPolicy(
            block: engine.policy(at: now),
            safety: .init(ownBundleID: "studio.hypertext.apps.curfew")
        )
    }

    @Test func anAppTheJudgeAllowsStaysInFront() async {
        let workspace = JudgeWorkspace()
        let recorder = JudgeRecorder(.allow)
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(), policy: { policy() }, judge: recorder.judge()
        )
        workspace.frontmost = ("notion.id", 30)
        enforcer.check(at: now)
        await enforcer.settleJudge()
        #expect(workspace.hidden.isEmpty)
        #expect(recorder.changes.map(\.kind) == [.appActivate])
        #expect(recorder.changes.first?.appName == "Notion")
    }

    @Test func anAppTheJudgeBlocksIsHiddenWithItsReason() async {
        let workspace = JudgeWorkspace()
        let recorder = JudgeRecorder(.block)
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(), policy: { policy() }, judge: recorder.judge()
        )
        workspace.frontmost = ("com.spotify.client", 20)
        enforcer.check(at: now)
        #expect(workspace.hidden.isEmpty)
        await enforcer.settleJudge()
        #expect(workspace.hidden == [20])
        #expect(workspace.verdicts.first??.reason == "Not part of: Snorkel")
    }

    @Test func aNewWindowTitleIsJudgedAgain() async {
        let workspace = JudgeWorkspace()
        let recorder = JudgeRecorder(.allow)
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(), policy: { policy() }, judge: recorder.judge()
        )
        workspace.frontmost = ("notion.id", 30)
        workspace.windowTitle = "Snorkel plan"
        enforcer.check(at: now)
        await enforcer.settleJudge()
        enforcer.check(at: now.addingTimeInterval(2))
        workspace.windowTitle = "Recipes"
        enforcer.check(at: now.addingTimeInterval(4))
        await enforcer.settleJudge()
        #expect(recorder.changes.map(\.kind) == [.appActivate, .window])
        #expect(recorder.changes.last?.windowTitle == "Recipes")
    }

    @Test func listedAppsAndOtherBrowsersNeverReachTheJudge() async {
        let workspace = JudgeWorkspace()
        let recorder = JudgeRecorder(.allow)
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(), policy: { policy() }, judge: recorder.judge()
        )
        workspace.frontmost = ("com.apple.dt.Xcode", 10)
        enforcer.check(at: now)
        workspace.frontmost = ("com.apple.Safari", 11)
        enforcer.check(at: now)
        await enforcer.settleJudge()
        #expect(recorder.changes.isEmpty)
        #expect(workspace.hidden == [11])
    }
}
