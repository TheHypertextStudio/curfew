import CoreGraphics
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct FullScreenLockoutModeTests {
    @Test("Default settings select coverAndRecover")
    func defaultMode() {
        #expect(CurfewSettings.default.fullScreenLockoutMode == .coverAndRecover)
    }

    @Test("Legacy settings payloads without fullScreenLockoutMode decode to coverAndRecover")
    func legacyPayloadDefaultsToCoverAndRecover() throws {
        let data = try JSONEncoder().encode(CurfewSettings.default)
        var raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        raw.removeValue(forKey: "fullScreenLockoutMode")
        let legacyData = try JSONSerialization.data(withJSONObject: raw)

        let decoded = try JSONDecoder().decode(CurfewSettings.self, from: legacyData)
        #expect(decoded.fullScreenLockoutMode == .coverAndRecover)
    }

    @Test(arguments: FullScreenLockoutMode.allCases)
    func modeRoundTripsThroughJSON(mode: FullScreenLockoutMode) throws {
        var settings = CurfewSettings.default
        settings.fullScreenLockoutMode = mode
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(CurfewSettings.self, from: encoded)
        #expect(decoded.fullScreenLockoutMode == mode)
    }
}

private enum Coverage {
    static let ownPID: pid_t = 100
    static let otherPID: pid_t = 200
    static let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    static func display(
        isAwake: Bool = true,
        isOnActiveSpace: Bool = true,
        isOcclusionVisible: Bool = true,
        windowsAbove: [OccludingWindowInfo] = []
    ) -> DisplayCoverageSnapshot {
        DisplayCoverageSnapshot(
            displayID: 1,
            frame: screen,
            isAwake: isAwake,
            isOnActiveSpace: isOnActiveSpace,
            isOcclusionVisible: isOcclusionVisible,
            windowsAbove: windowsAbove
        )
    }

    static func window(
        pid: pid_t = otherPID,
        ownerName: String = "Safari",
        bundleIdentifier: String? = "com.apple.Safari",
        frame: CGRect = screen,
        layer: Int = 0
    ) -> OccludingWindowInfo {
        OccludingWindowInfo(
            ownerPID: pid, ownerName: ownerName, bundleIdentifier: bundleIdentifier,
            frame: frame, layer: layer
        )
    }

    static func input(
        at uptime: TimeInterval,
        trigger: CoverageCheckTrigger = .tick,
        mode: FullScreenLockoutMode = .coverAndRecover,
        frontmostPID: pid_t? = ownPID,
        secondsSinceLastInput: TimeInterval = 0,
        display: DisplayCoverageSnapshot = display()
    ) -> LockoutCoverageInput {
        LockoutCoverageInput(
            uptime: uptime, trigger: trigger, mode: mode, ownPID: ownPID,
            frontmostPID: frontmostPID, secondsSinceLastInput: secondsSinceLastInput,
            displays: [display]
        )
    }

    /// A full-screen app on its own Space, with the lock left behind.
    static let bypassed = display(isOnActiveSpace: false, windowsAbove: [window()])
}

struct LockoutCoverageAuditTests {
    @Test("A covered display is audited every 2 s in use and every 10 s when idle")
    func auditIntervals() {
        var evaluator = LockoutCoverageEvaluator()
        #expect(evaluator.needsAudit(Coverage.input(at: 0)))
        _ = evaluator.evaluate(Coverage.input(at: 0))

        #expect(!evaluator.needsAudit(Coverage.input(at: 1)))
        #expect(evaluator.needsAudit(Coverage.input(at: 2)))
        #expect(!evaluator.needsAudit(Coverage.input(at: 9, secondsSinceLastInput: 60)))
        #expect(evaluator.needsAudit(Coverage.input(at: 10, secondsSinceLastInput: 60)))
    }

    @Test("A change or a failed quick check is audited at once")
    func immediateAudits() {
        var evaluator = LockoutCoverageEvaluator()
        _ = evaluator.evaluate(Coverage.input(at: 0))
        #expect(evaluator.needsAudit(Coverage.input(at: 0.1, trigger: .change)))
        #expect(evaluator.needsAudit(Coverage.input(at: 0.1, frontmostPID: Coverage.otherPID)))
        #expect(evaluator.needsAudit(Coverage.input(
            at: 0.1, display: Coverage.display(isOnActiveSpace: false)
        )))
        #expect(evaluator.needsAudit(Coverage.input(
            at: 0.1, display: Coverage.display(isOcclusionVisible: false)
        )))
    }

    @Test("Sleeping displays are never audited")
    func sleepingDisplays() {
        let evaluator = LockoutCoverageEvaluator()
        #expect(!evaluator.needsAudit(Coverage.input(
            at: 0, trigger: .change,
            display: Coverage.display(isAwake: false, isOnActiveSpace: false)
        )))
    }

    @Test("An open gap keeps being audited even when the quick checks pass")
    func recoveryKeepsAuditing() {
        var evaluator = LockoutCoverageEvaluator()
        // An app drawn above the panel passes every quick check.
        _ = evaluator.evaluate(Coverage.input(
            at: 0, display: Coverage.display(windowsAbove: [Coverage.window()])
        ))
        #expect(evaluator.isRecovering)
        #expect(evaluator.needsAudit(Coverage.input(at: 0.1)))
        _ = evaluator.evaluate(Coverage.input(at: 0.5))
        #expect(!evaluator.isRecovering)
    }
}

struct LockoutCoverageRecoveryTests {
    @Test("System and assistive windows, small panels and the desktop do not count as gaps")
    func coexistence() {
        var evaluator = LockoutCoverageEvaluator()
        let allowed = [
            Coverage.window(ownerName: "VoiceOver", bundleIdentifier: "com.apple.VoiceOver"),
            Coverage.window(
                ownerName: "AutomationModeUI",
                bundleIdentifier: "com.apple.dt.AutomationModeUI"
            ),
            Coverage.window(ownerName: "SecurityAgent", bundleIdentifier: nil),
            Coverage.window(ownerName: "loginwindow", bundleIdentifier: "com.apple.loginwindow"),
            Coverage.window(ownerName: "Window Server", bundleIdentifier: nil),
            Coverage.window(
                ownerName: "Zoom", bundleIdentifier: "us.zoom.xos",
                frame: CGRect(x: 1500, y: 800, width: 320, height: 180)
            ),
            Coverage.window(
                ownerName: "Finder", bundleIdentifier: "com.apple.finder", layer: -2_147_483_603
            )
        ]
        let decision = evaluator.evaluate(Coverage.input(
            at: 0, display: Coverage.display(windowsAbove: allowed)
        ))
        #expect(decision == LockoutCoverageDecision())
    }

    @Test("Recovery reattaches, then moves the app, then sleeps the displays")
    func escalation() {
        var evaluator = LockoutCoverageEvaluator()
        func actions(at uptime: TimeInterval) -> [LockoutCoverageAction] {
            evaluator.evaluate(Coverage.input(at: uptime, display: Coverage.bypassed)).actions
        }
        let exit = LockoutCoverageAction.exitApp(
            pid: Coverage.otherPID, bundleIdentifier: "com.apple.Safari"
        )
        #expect(actions(at: 100).isEmpty)
        #expect(actions(at: 100.5) == [.reattachPanels([1])])
        #expect(actions(at: 101.5) == [.reattachPanels([1]), exit])
        #expect(actions(at: 102) == [.reattachPanels([1])])
        #expect(actions(at: 105) == [.reattachPanels([1]), .sleepDisplays])
        #expect(actions(at: 106) == [.reattachPanels([1])])
        // Someone who wakes the display to keep going meets every step again.
        #expect(actions(at: 111.5) == [.reattachPanels([1]), exit])
        #expect(actions(at: 120) == [.reattachPanels([1]), .sleepDisplays])
    }

    @Test("A covered display ends recovery, so the next gap starts from the first step")
    func recoveryResets() {
        var evaluator = LockoutCoverageEvaluator()
        _ = evaluator.evaluate(Coverage.input(at: 0, display: Coverage.bypassed))
        #expect(evaluator.evaluate(Coverage.input(at: 3)).isCovered)
        let next = evaluator.evaluate(Coverage.input(at: 10, display: Coverage.bypassed))
        #expect(next.actions.isEmpty)
        #expect(next.uncoveredDisplayIDs == [1])
    }

    @Test("A window that leaves the lock partly visible never sleeps the displays")
    func translucentWindowsDoNotSleepDisplays() {
        var evaluator = LockoutCoverageEvaluator()
        let dimmed = Coverage.display(windowsAbove: [Coverage.window(ownerName: "Dimmer")])
        _ = evaluator.evaluate(Coverage.input(at: 0, display: dimmed))
        let late = evaluator.evaluate(Coverage.input(at: 60, display: dimmed))
        #expect(!late.actions.contains(.sleepDisplays))
    }

    @Test("An opaque window covering the lock sleeps the displays")
    func opaqueWindowSleepsDisplays() {
        var evaluator = LockoutCoverageEvaluator()
        let hidden = Coverage.display(isOcclusionVisible: false, windowsAbove: [Coverage.window()])
        _ = evaluator.evaluate(Coverage.input(at: 0, display: hidden))
        let late = evaluator.evaluate(Coverage.input(at: 5, display: hidden))
        #expect(late.actions.contains(.sleepDisplays))
    }

    @Test("Cover-only never touches other apps, and exit-first moves the app at once")
    func modes() {
        var coverOnly = LockoutCoverageEvaluator()
        _ = coverOnly.evaluate(Coverage.input(
            at: 0, mode: .coverOnly, display: Coverage.bypassed
        ))
        #expect(coverOnly.evaluate(Coverage.input(
            at: 60, mode: .coverOnly, display: Coverage.bypassed
        )).actions == [.reattachPanels([1])])

        var exitFirst = LockoutCoverageEvaluator()
        #expect(exitFirst.evaluate(Coverage.input(
            at: 0, mode: .exitFullScreen, display: Coverage.bypassed
        )).actions == [.exitApp(pid: Coverage.otherPID, bundleIdentifier: "com.apple.Safari")])
    }
}
