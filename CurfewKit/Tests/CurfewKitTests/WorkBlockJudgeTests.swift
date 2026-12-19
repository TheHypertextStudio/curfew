@testable import CurfewKit
import Foundation
import Testing

private actor FakeModel: WorkBlockModelJudge {
    enum Behavior: Sendable {
        case answer(WorkBlockModelAnswer)
        case fail
        case hang
    }

    private let behavior: Behavior
    private(set) var calls: [EnvironmentChange] = []
    private(set) var lastInput: WorkBlockJudgeInput?

    init(_ behavior: Behavior) {
        self.behavior = behavior
    }

    func judge(_ change: EnvironmentChange, input: WorkBlockJudgeInput) async throws
        -> WorkBlockModelAnswer {
        calls.append(change)
        lastInput = input
        switch behavior {
        case .answer(let answer):
            return answer
        case .fail:
            throw WorkBlockModelJudgeError.unavailable
        case .hang:
            try await Task.sleep(for: .seconds(30))
            throw WorkBlockModelJudgeError.timedOut
        }
    }
}

@Suite("Work block judge")
struct WorkBlockJudgeTests {
    private let safety = WorkBlockSafetySet(
        ownBundleID: "studio.hypertext.apps.curfew",
        terminalBundleIDs: ["com.mitchellh.ghostty"]
    )

    private func input(
        key: String = "block-1",
        apps: Set<String> = ["com.apple.dt.Xcode"],
        sites: Set<String> = ["https://github.com"],
        owner: Set<String> = [],
        profiles: Set<String> = []
    ) throws -> WorkBlockJudgeInput {
        try WorkBlockJudgeInput(
            blockKey: key,
            contexts: [WorkBlockContext(
                title: "Write the Snorkel report",
                details: "Draft section 2 in Google Docs",
                requiredApps: ["com.figma.Desktop"],
                requiredSites: [.validatedOrigin("https://docs.google.com")]
            )],
            allowList: WorkBlockAllowList(
                applicationBundleIDs: apps,
                webScopes: Set(sites.map { try BrowserDestinationScope.validatedOrigin($0) }),
                chromeProfileIDs: profiles
            ),
            ownerAllowedApps: owner
        )
    }

    private func app(_ bundleID: String, kind: EnvironmentChange.Kind = .appActivate)
        -> EnvironmentChange {
        EnvironmentChange(kind: kind, bundleID: bundleID, appName: bundleID)
    }

    private func tab(_ url: String?, title: String = "") -> EnvironmentChange {
        EnvironmentChange(
            kind: .tab, bundleID: "com.google.Chrome", appName: "Google Chrome",
            url: url, tabTitle: title
        )
    }

    private let blockAnswer = WorkBlockModelAnswer(
        decision: .block, reason: "Not part of: Write the Snorkel report", cacheScope: .host
    )

    @Test("The safety set is allowed without asking the model", arguments: [
        "studio.hypertext.apps.curfew", "com.mitchellh.ghostty", "com.apple.finder"
    ])
    func safetySet(bundleID: String) async throws {
        let model = FakeModel(.fail)
        let judge = WorkBlockJudge(safety: safety, model: model)
        let verdict = try await judge.verdict(for: app(bundleID), input: input())
        #expect(verdict.decision == .allow)
        #expect(verdict.decidedBy == .safetySet)
        #expect(await model.calls.isEmpty)
    }

    @Test("Another browser is blocked without asking the model")
    func otherBrowser() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let verdict = try await judge.verdict(for: app("com.apple.Safari"), input: input())
        #expect(verdict.decision == .block)
        #expect(verdict.decidedBy == .safetySet)
    }

    @Test("Chrome itself is allowed so each tab can be judged")
    func chromeApp() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let verdict = try await judge.verdict(for: app("com.google.Chrome"), input: input())
        #expect(verdict.decision == .allow)
    }

    @Test("The block's profile apps and the context's required apps are allowed", arguments: [
        "com.apple.dt.Xcode", "com.figma.Desktop", "COM.APPLE.DT.XCODE"
    ])
    func requiredApps(bundleID: String) async throws {
        let model = FakeModel(.fail)
        let judge = WorkBlockJudge(safety: safety, model: model)
        let verdict = try await judge.verdict(
            for: app(bundleID, kind: .appLaunch), input: input()
        )
        #expect(verdict.decision == .allow)
        #expect(verdict.decidedBy == .required)
        #expect(await model.calls.isEmpty)
    }

    @Test("Required sites from the profile and the context are allowed", arguments: [
        "https://github.com/TheHypertextStudio/curfew/pull/1",
        "https://docs.google.com/document/d/abc/edit"
    ])
    func requiredSites(url: String) async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let verdict = try await judge.verdict(for: tab(url), input: input())
        #expect(verdict.decision == .allow)
        #expect(verdict.decidedBy == .required)
    }

    @Test("A new tab page is allowed and a non-web page is blocked")
    func browserPages() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        #expect(try await judge.verdict(for: tab("chrome://newtab/"), input: input())
            .decision == .allow)
        #expect(try await judge.verdict(for: tab(nil), input: input()).decision == .allow)
        #expect(try await judge.verdict(for: tab("file:///etc/hosts"), input: input())
            .decision == .block)
    }

    @Test("An app the owner allowed until the block ends is allowed")
    func ownerAllowance() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let verdict = try await judge.verdict(
            for: app("com.spotify.client"), input: input(owner: ["com.spotify.client"])
        )
        #expect(verdict.decision == .allow)
        #expect(verdict.decidedBy == .owner)
    }

    @Test("A Chrome profile in the block's allow list is allowed")
    func chromeProfile() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let change = EnvironmentChange(
            kind: .chromeProfile, bundleID: "com.google.Chrome", appName: "Google Chrome",
            profileKey: "work"
        )
        let allowed = try await judge.verdict(for: change, input: input(profiles: ["work"]))
        #expect(allowed.decision == .allow)
        #expect(allowed.decidedBy == .required)
        let other = try await judge.verdict(for: change, input: input(profiles: ["home"]))
        #expect(other.decidedBy == .failClosed)
    }

    @Test("Anything else goes to the model with the block's full context")
    func modelDecides() async throws {
        let model = FakeModel(.answer(blockAnswer))
        let judge = WorkBlockJudge(safety: safety, model: model)
        let verdict = try await judge.verdict(
            for: tab("https://www.youtube.com/watch?v=1", title: "Cats"), input: input()
        )
        #expect(verdict.decision == .block)
        #expect(verdict.decidedBy == .model)
        #expect(verdict.reason == "Not part of: Write the Snorkel report")
        #expect(await model.lastInput?.contexts.first?.details == "Draft section 2 in Google Docs")
    }

    @Test("A host verdict answers later tabs on that host from the cache")
    func hostCache() async throws {
        let model = FakeModel(.answer(blockAnswer))
        let judge = WorkBlockJudge(safety: safety, model: model)
        _ = try await judge.verdict(for: tab("https://www.youtube.com/watch?v=1"), input: input())
        let second = try await judge.verdict(
            for: tab("https://www.youtube.com/shorts/2"), input: input()
        )
        #expect(second.decidedBy == .cache)
        #expect(second.decision == .block)
        #expect(await model.calls.count == 1)
    }

    @Test("An exact verdict does not cover other pages on the host")
    func exactCache() async throws {
        let model = FakeModel(.answer(.init(decision: .allow, reason: "Docs", cacheScope: .exact)))
        let judge = WorkBlockJudge(safety: safety, model: model)
        _ = try await judge.verdict(for: tab("https://example.com/a"), input: input())
        let same = try await judge.verdict(for: tab("https://example.com/a"), input: input())
        _ = try await judge.verdict(for: tab("https://example.com/b"), input: input())
        #expect(same.decidedBy == .cache)
        #expect(await model.calls.count == 2)
    }

    @Test("A new block starts with an empty cache")
    func cachePerBlock() async throws {
        let model = FakeModel(.answer(blockAnswer))
        let judge = WorkBlockJudge(safety: safety, model: model)
        _ = try await judge.verdict(for: app("com.spotify.client"), input: input(key: "a"))
        let next = try await judge.verdict(for: app("com.spotify.client"), input: input(key: "b"))
        #expect(next.decidedBy == .model)
        #expect(await model.calls.count == 2)
    }

    @Test("A tab verdict scoped to the app only covers its host")
    func tabNeverCachesAllOfChrome() {
        let change = EnvironmentChange(
            kind: .tab, bundleID: "com.google.Chrome", appName: "Chrome",
            url: "https://news.ycombinator.com/"
        )
        #expect(WorkBlockJudge.effectiveScope(.app, for: change) == .host)
        #expect(WorkBlockJudge.cacheKey(for: change, scope: .host) == "host:news.ycombinator.com")
    }

    @Test("A model failure blocks and says so")
    func failClosedOnError() async throws {
        let judge = WorkBlockJudge(safety: safety, model: FakeModel(.fail))
        let verdict = try await judge.verdict(for: app("com.spotify.client"), input: input())
        #expect(verdict.decision == .block)
        #expect(verdict.decidedBy == .failClosed)
        #expect(verdict.reason == WorkBlockJudge.failClosedReason)
    }

    @Test("A missing model blocks")
    func failClosedWithoutModel() async throws {
        let judge = WorkBlockJudge(safety: safety, model: nil)
        let verdict = try await judge.verdict(for: app("com.spotify.client"), input: input())
        #expect(verdict.decidedBy == .failClosed)
        #expect(verdict.reason == WorkBlockJudge.listOnlyReason)
        #expect(judge.checksWithModel == false)
    }

    @Test("A slow model blocks once the timeout passes")
    func failClosedOnTimeout() async throws {
        let judge = WorkBlockJudge(
            safety: safety,
            model: FakeModel(.hang),
            timeout: .milliseconds(50)
        )
        let started = ContinuousClock.now
        let verdict = try await judge.verdict(for: app("com.spotify.client"), input: input())
        #expect(verdict.decidedBy == .failClosed)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test("A fail-closed verdict is not cached, so the next change asks again")
    func failuresNotCached() async throws {
        let model = FakeModel(.fail)
        let judge = WorkBlockJudge(safety: safety, model: model)
        _ = try await judge.verdict(for: app("com.spotify.client"), input: input())
        _ = try await judge.verdict(for: app("com.spotify.client"), input: input())
        #expect(await model.calls.count == 2)
    }

    @Test("Verdicts encode with the shared protocol's names")
    func protocolNames() throws {
        let verdict = WorkBlockVerdict(
            decision: .block, reason: "r", cacheScope: .host, decidedBy: .failClosed
        )
        let json = try #require(String(bytes: JSONEncoder().encode(verdict), encoding: .utf8))
        #expect(json.contains("\"fail_closed\""))
        #expect(EnvironmentChange.Kind.chromeProfile.rawValue == "chrome_profile")
        #expect(WorkBlockVerdict.DecidedBy.safetySet.rawValue == "safety_set")
    }

    @Test("The judge input carries every running block's context and owner apps")
    func inputFromPolicy() throws {
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        var engine = WorkBlockEngine()
        engine.submit(WorkBlockObservation(
            source: .docket, key: "t1", title: "Ship Curfew", start: origin, plannedEnd: nil,
            allowList: .init(),
            context: WorkBlockContext(title: "Ship Curfew", details: "Finish the judge"),
            observedAt: origin
        ))
        engine.allowApplicationForRunningBlocks("com.spotify.client", at: origin)
        let policy = try #require(engine.policy(at: origin.addingTimeInterval(1)))
        let input = WorkBlockJudgeInput(policy: policy)
        #expect(input.contexts == [WorkBlockContext(
            title: "Ship Curfew",
            details: "Finish the judge"
        )])
        #expect(input.ownerAllowedApps == ["com.spotify.client"])
        #expect(input.blockKey == policy.blocks[0].id.uuidString)
    }

    @Test("A block saved before contexts existed falls back to its title")
    func legacyBlockDecodes() throws {
        let origin = Date(timeIntervalSince1970: 1_800_000_000)
        var engine = WorkBlockEngine()
        engine.submit(WorkBlockObservation(
            source: .manual, key: "m", title: "Focus", start: origin,
            plannedEnd: origin.addingTimeInterval(60), allowList: .init(), observedAt: origin
        ))
        var block = engine.blocks[0]
        block.storedContext = nil
        let data = try JSONEncoder().encode(block)
        let decoded = try JSONDecoder().decode(WorkBlock.self, from: data)
        #expect(decoded.context == WorkBlockContext(title: "Focus"))
    }
}
