@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
private final class FakeWorkspace {
    var frontmost: (bundleID: String, pid: pid_t)?
    var hidesSucceed = true
    var hidden: [pid_t] = []
    var activated: [String] = []
    var terminated: [pid_t] = []
    var blockedPanels: [String] = []
    var blockedKinds: [WorkBlockBlockedKind] = []
    var focusReports: [BrowserProfileFocus] = []
    var minimized: [pid_t] = []
    var minimizeSucceeds = true
    var blockedVerdicts: [WorkBlockVerdict?] = []
    var windowTitle: String?

    func system() -> WorkBlockAppEnforcer.System {
        WorkBlockAppEnforcer.System(
            frontmost: { [unowned self] in frontmost },
            hide: { [unowned self] pid in
                hidden.append(pid)
                if hidesSucceed { frontmost = nil }
                return hidesSucceed
            },
            activate: { [unowned self] bundleID in activated.append(bundleID) },
            terminate: { [unowned self] pid in terminated.append(pid) },
            showBlocked: { [unowned self] bundleID, kind, verdict in
                blockedVerdicts.append(verdict)
                blockedPanels.append(bundleID)
                blockedKinds.append(kind)
            },
            profileFocus: { [unowned self] in focusReports },
            minimizeFrontWindow: { [unowned self] pid in
                minimized.append(pid)
                return minimizeSucceeds
            },
            describe: { [unowned self] _ in ("App", windowTitle) }
        )
    }
}

@MainActor
struct WorkBlockAppEnforcerTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func policy(
        running: Bool = true,
        requiresChromeExtension: Bool = true
    ) -> WorkBlockAppPolicy {
        var engine = WorkBlockEngine()
        if running {
            engine.submit(WorkBlockObservation(
                source: .docket, key: "s", title: "Snorkel", start: now, plannedEnd: nil,
                allowList: .init(applicationBundleIDs: ["com.apple.dt.Xcode"]), observedAt: now
            ))
        }
        return WorkBlockAppPolicy(
            block: engine.policy(at: now),
            safety: .init(ownBundleID: "studio.hypertext.apps.curfew"),
            requiresChromeExtension: requiresChromeExtension
        )
    }

    @Test func aBlockedAppIsHiddenAndTheLastAllowedAppReturns() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.apple.dt.Xcode", 10)
        enforcer.check(at: now)
        workspace.frontmost = ("com.spotify.client", 20)
        enforcer.check(at: now)

        #expect(workspace.hidden == [20])
        #expect(workspace.activated == ["com.apple.dt.Xcode"])
        #expect(workspace.blockedPanels == ["com.spotify.client"])
        #expect(workspace.terminated.isEmpty)
    }

    @Test func safetySetAppsAreNeverHidden() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        for bundleID in [
            "com.apple.finder",
            "com.apple.systempreferences",
            "studio.hypertext.apps.curfew"
        ] {
            workspace.frontmost = (bundleID, 30)
            enforcer.check(at: now)
        }
        #expect(workspace.hidden.isEmpty)
    }

    @Test func withoutABlockNothingIsHidden() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(),
            policy: { policy(running: false) }
        )
        workspace.frontmost = ("com.spotify.client", 20)
        enforcer.check(at: now)
        #expect(workspace.hidden.isEmpty)
        #expect(workspace.blockedPanels.isEmpty)
    }

    @Test func anAppThatRefusesToHideTwiceIsQuit() {
        let workspace = FakeWorkspace()
        workspace.hidesSucceed = false
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.spotify.client", 20)
        enforcer.check(at: now)
        #expect(workspace.terminated.isEmpty)
        enforcer.check(at: now.addingTimeInterval(2))
        #expect(workspace.terminated == [20])
    }

    @Test func safariIsHiddenWithTheBrowserNotice() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.apple.Safari", 30)
        enforcer.check(at: now)
        #expect(workspace.hidden == [30])
        #expect(workspace.blockedKinds == [.otherBrowser])
    }

    @Test func aChromeProfileWithoutTheExtensionIsMinimizedOnceTheGraceRunsOut() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.google.Chrome", 40)
        enforcer.check(at: now)
        #expect(workspace.minimized.isEmpty)
        enforcer.check(at: now.addingTimeInterval(2))
        #expect(workspace.minimized == [40])
        #expect(workspace.hidden.isEmpty)
        #expect(workspace.blockedKinds == [.chromeProfile])
    }

    @Test func chromeStaysOpenWhileNobodyCanAddTheExtension() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(),
            policy: { policy(requiresChromeExtension: false) }
        )
        workspace.frontmost = ("com.google.Chrome", 40)
        enforcer.check(at: now)
        enforcer.check(at: now.addingTimeInterval(ChromeProfileCheck.grace + 1))
        #expect(workspace.minimized.isEmpty)
        #expect(workspace.hidden.isEmpty)
        #expect(workspace.blockedPanels.isEmpty)

        workspace.frontmost = ("com.apple.Safari", 50)
        enforcer.check(at: now.addingTimeInterval(10))
        #expect(workspace.hidden == [50])
        #expect(workspace.blockedKinds == [.otherBrowser])
    }

    @Test func theWorkChromeProfileStaysUsable() {
        let workspace = FakeWorkspace()
        workspace.focusReports = [BrowserProfileFocus(
            profileKey: "work", focused: true, reportedAt: now, seenAt: now
        )]
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.google.Chrome", 40)
        enforcer.check(at: now)
        enforcer.check(at: now.addingTimeInterval(5))
        #expect(workspace.minimized.isEmpty)
        #expect(workspace.blockedPanels.isEmpty)
    }

    @Test func chromeIsHiddenWhenItsWindowCannotBeMinimized() {
        let workspace = FakeWorkspace()
        workspace.minimizeSucceeds = false
        let enforcer = WorkBlockAppEnforcer(system: workspace.system(), policy: { policy() })
        workspace.frontmost = ("com.google.Chrome", 40)
        enforcer.check(at: now)
        enforcer.check(at: now.addingTimeInterval(2))
        #expect(workspace.hidden == [40])
    }

    @Test func chromeIsLeftAloneWithoutABlock() {
        let workspace = FakeWorkspace()
        let enforcer = WorkBlockAppEnforcer(
            system: workspace.system(),
            policy: { policy(running: false) }
        )
        workspace.frontmost = ("com.google.Chrome", 40)
        enforcer.check(at: now)
        enforcer.check(at: now.addingTimeInterval(5))
        #expect(workspace.minimized.isEmpty)
    }
}
