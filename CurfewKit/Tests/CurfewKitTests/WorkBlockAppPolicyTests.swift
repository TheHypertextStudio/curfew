@testable import CurfewKit
import Foundation
import Testing

@Suite("Work block app policy")
struct WorkBlockAppPolicyTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func policy(
        apps: Set<String> = ["com.apple.dt.Xcode"],
        state: WorkBlockState = .active
    ) -> WorkBlockAppPolicy {
        var engine = WorkBlockEngine()
        engine.submit(WorkBlockObservation(
            source: .calendar, key: "e", title: "Snorkel", start: origin,
            plannedEnd: origin.addingTimeInterval(3600),
            allowList: .init(applicationBundleIDs: apps), observedAt: origin
        ))
        if state == .unhealthy { engine.markUnhealthy(.calendar) }
        if state == .onBreak { engine.beginBreak(until: origin.addingTimeInterval(600)) }
        return WorkBlockAppPolicy(
            block: engine.policy(at: origin.addingTimeInterval(1)),
            safety: WorkBlockSafetySet(
                ownBundleID: "studio.hypertext.apps.curfew",
                terminalBundleIDs: ["com.mitchellh.ghostty"],
                passwordManagerBundleID: "com.1password.1password"
            )
        )
    }

    @Test("An app outside the block's profile is blocked")
    func outsideBlocked() {
        #expect(policy().decision(for: "com.google.Chrome.canary") == .block)
    }

    @Test("An app in the block's profile is allowed")
    func insideAllowed() {
        #expect(policy().decision(for: "com.apple.dt.Xcode") == .allow)
    }

    @Test("The safety set is always allowed", arguments: [
        "studio.hypertext.apps.curfew", "com.apple.finder", "com.apple.systempreferences",
        "com.apple.SystemSettings", "com.mitchellh.ghostty", "com.1password.1password",
        "com.apple.loginwindow", "com.apple.dock"
    ])
    func safetyAllowed(bundleID: String) {
        #expect(policy(apps: []).decision(for: bundleID) == .allow)
        #expect(policy(apps: []).mayTerminate(bundleID) == false)
    }

    @Test("Nothing is blocked without a running block")
    func noBlock() {
        let none = WorkBlockAppPolicy(block: nil, safety: .init(ownBundleID: nil))
        #expect(none.decision(for: "com.spotify.client") == .allow)
    }

    @Test("A break lets everything through")
    func breakAllows() {
        #expect(policy(state: .onBreak).decision(for: "com.spotify.client") == .allow)
    }

    @Test("An unhealthy source still blocks")
    func unhealthyFailsClosed() {
        #expect(policy(state: .unhealthy).decision(for: "com.spotify.client") == .block)
    }

    @Test("Bundle ids compare without case")
    func caseInsensitive() {
        #expect(policy().decision(for: "COM.APPLE.DT.XCODE") == .allow)
    }

    @Test("Two failed hides within ten seconds lead to termination")
    func terminateAfterTwoFailures() {
        var tracker = WorkBlockHideTracker()
        let terminate1 = tracker.recordFailedHide("com.spotify.client", at: origin)
        #expect(!terminate1)
        let terminate2 = tracker.recordFailedHide(
            "com.spotify.client",
            at: origin.addingTimeInterval(4)
        )
        #expect(terminate2)
        var spaced = WorkBlockHideTracker()
        _ = spaced.recordFailedHide("com.spotify.client", at: origin)
        let terminate3 = spaced.recordFailedHide(
            "com.spotify.client",
            at: origin.addingTimeInterval(11)
        )
        #expect(!terminate3)
    }

    @Test("Audit details carry only the bundle id and the decision")
    func auditIsPrivacyMinimal() {
        let detail = WorkBlockAppPolicy.auditDetail(
            bundleID: "com.spotify.client",
            decision: .block
        )
        #expect(Set(detail.keys) == ["bundleID", "decision"])
        #expect(detail["bundleID"] == .string("com.spotify.client"))
        #expect(detail["decision"] == .string("blocked"))
    }

    @Test(
        "Other browsers are blocked even when a profile lists them, and cannot be allowed by reason"
    )
    func otherBrowsersBlocked() {
        let listed = policy(apps: ["com.apple.Safari", "org.mozilla.firefox"])
        #expect(listed.decision(for: "com.apple.Safari") == .block)
        #expect(listed.decision(for: "org.mozilla.firefox") == .block)
        #expect(!listed.allowsReasonedAccess(for: "com.apple.Safari"))
        #expect(listed.allowsReasonedAccess(for: "com.spotify.client"))
    }

    @Test("Chrome is the work browser and stays allowed")
    func chromeAllowed() {
        #expect(policy().decision(for: "com.google.Chrome") == .allow)
        #expect(WorkBlockBrowsers.isWorkBrowser("com.google.Chrome"))
        #expect(!WorkBlockBrowsers.isWorkBrowser("com.google.Chrome.canary"))
    }
}
