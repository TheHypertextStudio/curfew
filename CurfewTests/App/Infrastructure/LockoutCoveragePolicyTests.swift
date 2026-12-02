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

private enum CoverageTestFixture {
    static let ownPID: pid_t = 100
    static let otherPID: pid_t = 200
    static let displayFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    static func display(
        id: CGDirectDisplayID = 1,
        isAwake: Bool = true,
        isOnActiveSpace: Bool = true,
        isOcclusionVisible: Bool = true,
        windowsAbove: [OccludingWindowInfo] = []
    ) -> DisplayCoverageSnapshot {
        DisplayCoverageSnapshot(
            displayID: id,
            frame: displayFrame,
            isAwake: isAwake,
            isOnActiveSpace: isOnActiveSpace,
            isOcclusionVisible: isOcclusionVisible,
            windowsAbove: windowsAbove
        )
    }

    static func occluder(
        pid: pid_t = otherPID,
        ownerName: String = "Safari",
        bundleIdentifier: String? = "com.apple.Safari",
        frame: CGRect? = nil
    ) -> OccludingWindowInfo {
        OccludingWindowInfo(
            ownerPID: pid,
            ownerName: ownerName,
            bundleIdentifier: bundleIdentifier,
            frame: frame ?? displayFrame,
            layer: 0
        )
    }

    static func input(
        at now: Date,
        trigger: CoverageCheckTrigger = .tick,
        isEnforcingLockout: Bool = true,
        isScreensaverHandoff: Bool = false,
        mode: FullScreenLockoutMode = .coverAndRecover,
        frontmostPID: pid_t? = ownPID,
        secondsSinceLastInput: TimeInterval = 0,
        isSecureInputEnabled: Bool = false,
        displays: [DisplayCoverageSnapshot]? = nil
    ) -> LockoutCoverageInput {
        LockoutCoverageInput(
            now: now,
            trigger: trigger,
            isEnforcingLockout: isEnforcingLockout,
            isScreensaverHandoff: isScreensaverHandoff,
            mode: mode,
            ownPID: ownPID,
            frontmostPID: frontmostPID,
            secondsSinceLastInput: secondsSinceLastInput,
            isSecureInputEnabled: isSecureInputEnabled,
            displays: displays ?? [display()]
        )
    }
}

struct LockoutCoverageBudgetTests {
    @Test("Never audits window list when unlocked, asleep, or handed off to screensaver")
    func zeroPollingWhenInactive() {
        var evaluator = LockoutCoverageEvaluator()
        let now = Date(timeIntervalSince1970: 1000)
        let offSpace = [CoverageTestFixture.display(isOnActiveSpace: false)]

        let unlocked = evaluator.evaluate(CoverageTestFixture.input(
            at: now, isEnforcingLockout: false,
            frontmostPID: CoverageTestFixture.otherPID, displays: offSpace
        ))
        #expect(unlocked.stage == .covered)
        #expect(!unlocked.shouldRunWindowListAudit)
        #expect(!unlocked.shouldSwallowNonCurfewInput)

        let asleep = evaluator.evaluate(CoverageTestFixture.input(
            at: now.addingTimeInterval(1),
            frontmostPID: CoverageTestFixture.otherPID,
            displays: [CoverageTestFixture.display(isAwake: false, isOnActiveSpace: false)]
        ))
        #expect(!asleep.shouldRunWindowListAudit)
        #expect(!asleep.shouldSwallowNonCurfewInput)

        let saver = evaluator.evaluate(CoverageTestFixture.input(
            at: now.addingTimeInterval(2), isScreensaverHandoff: true, displays: offSpace
        ))
        #expect(!saver.shouldRunWindowListAudit)
        #expect(!saver.shouldSwallowNonCurfewInput)
    }

    @Test("Covered ticks stay 0 Hz when idle and rate-limit active-user safety net to 10s")
    func performanceBudgetGating() {
        var evaluator = LockoutCoverageEvaluator()
        let start = Date(timeIntervalSince1970: 1000)

        let entry = evaluator.evaluate(
            CoverageTestFixture.input(at: start, trigger: .lockoutEntered)
        )
        #expect(entry.shouldRunWindowListAudit)

        let idleTick = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(1), secondsSinceLastInput: 8
        ))
        #expect(!idleTick.shouldRunWindowListAudit)

        let activeEarly = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(5), secondsSinceLastInput: 1
        ))
        #expect(!activeEarly.shouldRunWindowListAudit)

        let activeSafetyNet = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(11), secondsSinceLastInput: 1
        ))
        #expect(activeSafetyNet.shouldRunWindowListAudit)

        let fastFailure = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(12),
            frontmostPID: CoverageTestFixture.otherPID,
            secondsSinceLastInput: 20
        ))
        #expect(fastFailure.shouldRunWindowListAudit)
    }

    @Test("Space-change window audit is debounced over 150ms")
    func spaceChangeDebounced() {
        var evaluator = LockoutCoverageEvaluator()
        let start = Date(timeIntervalSince1970: 2000)

        let first = evaluator.evaluate(
            CoverageTestFixture.input(at: start, trigger: .activeSpaceChanged)
        )
        #expect(first.shouldRunWindowListAudit)

        let tooSoon = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(0.05), trigger: .activeSpaceChanged
        ))
        #expect(!tooSoon.shouldRunWindowListAudit)

        let afterDebounce = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(0.20), trigger: .activeSpaceChanged
        ))
        #expect(afterDebounce.shouldRunWindowListAudit)
    }
}

struct LockoutCoveragePolicyTests {
    @Test("System, assistive owners, and small HUDs under 35% do not trigger escalation")
    func allowlistAndAreaThreshold() {
        var evaluator = LockoutCoverageEvaluator()
        let now = Date(timeIntervalSince1970: 3000)
        let smallPIP = CGRect(x: 1500, y: 800, width: 320, height: 180)
        let allowed = [
            CoverageTestFixture.occluder(
                pid: 201, ownerName: "VoiceOver", bundleIdentifier: "com.apple.VoiceOver"
            ),
            CoverageTestFixture.occluder(
                pid: 202, ownerName: "SecurityAgent", bundleIdentifier: nil
            ),
            CoverageTestFixture.occluder(
                pid: 203, ownerName: "ControlCenter", bundleIdentifier: nil
            ),
            CoverageTestFixture.occluder(
                pid: 204, ownerName: "Zoom", bundleIdentifier: "us.zoom.xos", frame: smallPIP
            )
        ]

        let decision = evaluator.evaluate(CoverageTestFixture.input(
            at: now, trigger: .lockoutEntered,
            displays: [CoverageTestFixture.display(windowsAbove: allowed)]
        ))
        #expect(decision.stage == .covered)
        #expect(decision.action == .none)
        #expect(!decision.shouldSwallowNonCurfewInput)
        #expect(decision.uncoveredDisplayIDs.isEmpty)
    }

    @Test("coverAndRecover escalates through Stages 0-3 with cooldowns and resets on recovery")
    func escalationProgressionAndRecovery() {
        var evaluator = LockoutCoverageEvaluator()
        let start = Date(timeIntervalSince1970: 4000)
        let blocked = [CoverageTestFixture.display(
            isOnActiveSpace: false, windowsAbove: [CoverageTestFixture.occluder()]
        )]

        let stage0 = evaluator.evaluate(CoverageTestFixture.input(
            at: start, trigger: .lockoutEntered,
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(stage0.stage == .inPlaceCover)
        #expect(stage0.action == .none)
        #expect(!stage0.shouldSwallowNonCurfewInput)
        #expect(stage0.uncoveredDisplayIDs == [1])

        let stage1 = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(0.5),
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(stage1.stage == .reattachPanels)
        #expect(stage1.action == .reattachOffSpacePanels([1]))
        #expect(stage1.shouldSwallowNonCurfewInput)

        let stage2 = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(1.6),
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(stage2.stage == .gracefulExit)
        #expect(stage2.action == .gracefulExitApp(
            pid: CoverageTestFixture.otherPID, bundleIdentifier: "com.apple.Safari"
        ))
        #expect(stage2.occludingBundleIdentifier == "com.apple.Safari")

        let stage2Cooldown = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(2.5),
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(stage2Cooldown.stage == .gracefulExit)
        #expect(stage2Cooldown.action == .none)

        let stage3 = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(5.1),
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(stage3.stage == .systemBackstop)
        #expect(stage3.action == .invokeSystemBackstop)
        #expect(stage3.shouldSwallowNonCurfewInput)

        let recovered = evaluator.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(6.0), trigger: .occlusionChanged
        ))
        #expect(recovered.stage == .covered)
        #expect(recovered.action == .none)
        #expect(!recovered.shouldSwallowNonCurfewInput)
    }

    @Test("coverOnly stops at panel reattachment and exitFullScreen exits immediately")
    func modeOverrides() {
        var coverOnly = LockoutCoverageEvaluator()
        let start = Date(timeIntervalSince1970: 5000)
        let blocked = [CoverageTestFixture.display(
            isOnActiveSpace: false, windowsAbove: [CoverageTestFixture.occluder()]
        )]

        _ = coverOnly.evaluate(CoverageTestFixture.input(
            at: start, trigger: .lockoutEntered, mode: .coverOnly,
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        let lateCoverOnly = coverOnly.evaluate(CoverageTestFixture.input(
            at: start.addingTimeInterval(10), mode: .coverOnly,
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(lateCoverOnly.stage == .reattachPanels)
        #expect(lateCoverOnly.action == .reattachOffSpacePanels([1]))

        var exitFirst = LockoutCoverageEvaluator()
        let immediateExit = exitFirst.evaluate(CoverageTestFixture.input(
            at: start, trigger: .lockoutEntered, mode: .exitFullScreen,
            frontmostPID: CoverageTestFixture.otherPID, displays: blocked
        ))
        #expect(immediateExit.stage == .gracefulExit)
        #expect(immediateExit.action == .gracefulExitApp(
            pid: CoverageTestFixture.otherPID, bundleIdentifier: "com.apple.Safari"
        ))
    }

    @Test("Secure Keyboard Entry is surfaced even when displays are covered")
    func secureInputSurfaced() {
        var evaluator = LockoutCoverageEvaluator()
        let decision = evaluator.evaluate(CoverageTestFixture.input(
            at: Date(timeIntervalSince1970: 6000), isSecureInputEnabled: true
        ))
        #expect(decision.stage == .covered)
        #expect(decision.secureInputBlocked)
    }
}
