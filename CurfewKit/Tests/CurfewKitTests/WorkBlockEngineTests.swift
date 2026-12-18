@testable import CurfewKit
import Foundation
import Testing

@Suite("Work block engine")
struct WorkBlockEngineTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date {
        origin.addingTimeInterval(minutes * 60)
    }

    private func allowList(_ apps: String...) -> WorkBlockAllowList {
        WorkBlockAllowList(applicationBundleIDs: Set(apps))
    }

    private func observation(
        _ source: WorkBlockSource = .calendar,
        key: String = "event-1",
        start: Double = 0,
        end: Double? = 60,
        apps: WorkBlockAllowList? = nil,
        observedAt: Double = 0
    ) -> WorkBlockObservation {
        WorkBlockObservation(
            source: source,
            key: key,
            title: "Snorkel",
            start: at(start),
            plannedEnd: end.map(at),
            allowList: apps ?? allowList("com.apple.dt.Xcode"),
            observedAt: at(observedAt)
        )
    }

    @Test("A submitted block is active from its start until its planned end")
    func startAndEnd() throws {
        var engine = WorkBlockEngine()
        let result1 = engine.submit(observation(start: 10, end: 70))
        #expect(result1)
        #expect(engine.policy(at: at(5)) == nil)
        let policy = try #require(engine.policy(at: at(10)))
        #expect(policy.blocks.map(\.source) == [.calendar])
        #expect(policy.plannedEnd == at(70))
        #expect(policy.allowList.applicationBundleIDs == ["com.apple.dt.Xcode"])
        #expect(policy.state == .active)
        #expect(engine.policy(at: at(70)) == nil)
    }

    @Test("An open-ended block ends when its source ends it")
    func openEndedSourceEnds() {
        var engine = WorkBlockEngine()
        engine.submit(observation(.docket, key: "session", end: nil))
        #expect(engine.policy(at: at(500)) != nil)
        let result2 = engine.end(source: .docket, key: "session", observedAt: at(501))
        #expect(result2)
        #expect(engine.policy(at: at(502)) == nil)
    }

    @Test("A source cannot end a block with a planned end before that end")
    func plannedBlockCannotEndEarly() {
        var engine = WorkBlockEngine()
        engine.submit(observation(end: 60))
        let result3 = engine.end(source: .calendar, key: "event-1", observedAt: at(10))
        #expect(!result3)
        #expect(engine.policy(at: at(30)) != nil)
        #expect(engine.policy(at: at(60)) == nil)
    }

    @Test("Overlapping blocks merge their allow lists and run until the later end")
    func overlapMerge() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(
            .calendar,
            key: "a",
            end: 60,
            apps: allowList("com.figma.Desktop")
        ))
        engine.submit(observation(.docket, key: "s", end: nil, apps: allowList("com.linear")))
        let policy = try #require(engine.policy(at: at(30)))
        #expect(Set(policy.blocks.map(\.source)) == [.calendar, .docket])
        #expect(policy.allowList.applicationBundleIDs == ["com.figma.Desktop", "com.linear"])
        #expect(policy.plannedEnd == nil)
        engine.end(source: .docket, key: "s", observedAt: at(31))
        #expect(try #require(engine.policy(at: at(32))).plannedEnd == at(60))
    }

    @Test("A newer observation that would shorten an active block is ignored")
    func shorteningIgnored() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(end: 90))
        engine.submit(observation(end: 30, observedAt: 10))
        #expect(try #require(engine.policy(at: at(45))).plannedEnd == at(90))
        engine.submit(observation(end: 120, observedAt: 20))
        #expect(try #require(engine.policy(at: at(100))).plannedEnd == at(120))
    }

    @Test("A stale observation is rejected")
    func staleRejected() {
        var engine = WorkBlockEngine()
        engine.submit(observation(key: "a", end: 60, observedAt: 10))
        let result4 = engine.submit(observation(key: "b", end: 600, observedAt: 5))
        #expect(!result4)
        #expect(engine.policy(at: at(100)) == nil)
    }

    @Test("An unhealthy source keeps its block and fails closed")
    func unhealthySourceFailsClosed() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(.docket, key: "s", end: nil))
        engine.markUnhealthy(.docket)
        let policy = try #require(engine.policy(at: at(10)))
        #expect(policy.state == .unhealthy)
        #expect(policy.allowList.applicationBundleIDs == ["com.apple.dt.Xcode"])
        engine.markHealthy(.docket)
        #expect(try #require(engine.policy(at: at(11))).state == .active)
    }

    @Test("A break pauses enforcement and the block resumes when it ends")
    func breakState() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(end: 60))
        engine.beginBreak(until: at(25))
        #expect(try #require(engine.policy(at: at(20))).state == .onBreak)
        #expect(try #require(engine.policy(at: at(25))).state == .active)
    }

    @Test("Engine state survives an encode and decode round trip")
    func codableRoundTrip() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(.hook, key: "h", end: 45))
        let data = try JSONEncoder().encode(engine)
        var restored = try JSONDecoder().decode(WorkBlockEngine.self, from: data)
        #expect(restored.policy(at: at(10)) == engine.policy(at: at(10)))
        let result5 = restored.submit(observation(.hook, key: "h", end: 10, observedAt: -1))
        #expect(!result5)
    }

    @Test("A title picks the matching profile, else the default profile")
    func profileMatching() {
        let snorkel = WorkBlockProfile(name: "Snorkel", allowList: allowList("a"))
        let fallback = WorkBlockProfile(
            name: "Deep work",
            allowList: allowList("b"),
            isDefault: true
        )
        let profiles = [fallback, snorkel]
        #expect(WorkBlockProfile.matching(title: "snorkel", in: profiles) == snorkel)
        #expect(WorkBlockProfile.matching(title: "Label 40 Snorkel tasks", in: profiles) == snorkel)
        #expect(WorkBlockProfile.matching(title: "Lunch", in: profiles) == fallback)
        #expect(WorkBlockProfile.matching(title: "Lunch", in: [snorkel]) == nil)
    }

    @Test("An app allowed until the block ends stays allowed until the block ends and not after")
    func addedAppLastsForTheBlockOnly() throws {
        var engine = WorkBlockEngine()
        engine.submit(observation(key: "a", end: 60))
        engine.allowApplicationForRunningBlocks("com.figma.Desktop", at: at(5))
        engine.submit(observation(key: "a", end: 60, observedAt: 10))
        let during = try #require(engine.policy(at: at(30)))
        #expect(during.allowList.applicationBundleIDs.contains("com.figma.Desktop"))
        engine.submit(observation(key: "b", start: 70, end: 120, observedAt: 65))
        let next = try #require(engine.policy(at: at(80)))
        #expect(!next.allowList.applicationBundleIDs.contains("com.figma.Desktop"))
    }

    @Test("A block allows one break and no second one")
    func oneBreakPerBlock() {
        var engine = WorkBlockEngine()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let started = engine.submit(WorkBlockObservation(
            source: .manual, key: "m", title: "Writing", start: now,
            plannedEnd: now.addingTimeInterval(3600), allowList: .init(), observedAt: now
        ))
        #expect(started)
        let first = engine.takeBreak(for: 900, at: now)
        #expect(first)
        #expect(engine.policy(at: now.addingTimeInterval(60))?.state == .onBreak)
        let second = engine.takeBreak(for: 900, at: now.addingTimeInterval(1000))
        #expect(!second)
        #expect(engine.policy(at: now.addingTimeInterval(1000))?.state == .active)
    }
}
