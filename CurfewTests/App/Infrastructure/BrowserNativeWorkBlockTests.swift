@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Website limits that come from a work block alone, with no Docket task running.
@MainActor
struct BrowserNativeWorkBlockTests {
    @Test func aBlockWithoutDocketReachesChromeAndLeavesWithIt() throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        try fixture.runtime.setEnforcementEnabled(true, at: fixture.now)
        #expect(try fixture.store.readPolicy()?.policy == nil)

        let profile = WorkBlockProfile(name: "Writing")
        fixture.workBlocks.saveProfile(profile)
        fixture.workBlocks.startManualBlock(profile: profile, minutes: 25, at: fixture.now)
        fixture.runtime.refreshWorkBlockPolicy(at: fixture.now.addingTimeInterval(1))
        let policy = try #require(try fixture.store.readPolicy()?.policy)
        #expect(policy.workBlock?.title == "Writing")
        #expect(policy.scopes.isEmpty)

        // Nothing changed, so Chrome is not asked to rebuild its rules.
        let revision = try fixture.store.readPolicy()?.revision
        fixture.runtime.refreshWorkBlockPolicy(at: fixture.now.addingTimeInterval(2))
        #expect(try fixture.store.readPolicy()?.revision == revision)

        fixture.runtime.refreshWorkBlockPolicy(at: fixture.now.addingTimeInterval(26 * 60))
        #expect(try fixture.store.readPolicy()?.policy == nil)
    }

    @Test func aBlockLeavesChromeAloneWhileWebsiteLimitsAreOff() throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        try fixture.runtime.setEnforcementEnabled(false, at: fixture.now)
        let profile = WorkBlockProfile(name: "Writing")
        fixture.workBlocks.startManualBlock(profile: profile, minutes: 25, at: fixture.now)
        fixture.runtime.refreshWorkBlockPolicy(at: fixture.now.addingTimeInterval(1))
        #expect(try fixture.store.readPolicy()?.policy == nil)
    }

    @Test func theBlockedPageOpensWorkBlocksSettings() async throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        var opened = 0
        fixture.runtime.onOpenSettings = { opened += 1 }
        let request = try BrowserNativeRequest.decode(Data(
            #"{"schemaVersion":"browser-host/1","requestId":"open","type":"open_settings"}"#.utf8
        ))
        let id = try fixture.store.enqueue(request, at: Date())
        await fixture.runtime.processPending()
        #expect(opened == 1)
        #expect(try fixture.store.response(id: id)?.result?.decision == "grant")
    }

    @Test func theJudgeOpensAnOnTaskSiteForTheRestOfTheBlock() async throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        var asked: [EnvironmentChange] = []
        fixture.runtime.judgeTab = { change, _ in
            asked.append(change)
            return WorkBlockVerdict(
                decision: .allow, reason: "The docs belong to the task.",
                cacheScope: .host, decidedBy: .model
            )
        }
        let id = try fixture.judge("https://docs.example", title: "Labeling guide")
        await fixture.runtime.processPending()

        let result = try #require(try fixture.store.response(id: id)?.result)
        #expect(result.decision == "grant")
        #expect(result.reason == "The docs belong to the task.")
        #expect(asked.first?.kind == .tab)
        #expect(asked.first?.tabTitle == "Labeling guide")
        let scopes = try #require(try fixture.store.readPolicy()?.policy?.scopes)
        #expect(try scopes.contains(.validatedOrigin("https://docs.example")))
    }

    @Test func anOffTaskSiteStaysClosedWithTheJudgesReason() async throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        fixture.runtime.judgeTab = { _, _ in
            WorkBlockVerdict(
                decision: .block, reason: "Video sites aren't part of this task.",
                cacheScope: .host, decidedBy: .model
            )
        }
        let id = try fixture.judge("https://videos.example")
        await fixture.runtime.processPending()

        let result = try #require(try fixture.store.response(id: id)?.result)
        #expect(result.decision == "deny")
        #expect(result.reason == "Video sites aren't part of this task.")
        #expect(try fixture.store.readPolicy()?.policy?.scopes.isEmpty == true)
    }

    @Test func withoutAJudgeChromeKeepsToTheList() async throws {
        let fixture = try WorkBlockBrowserFixture()
        defer { fixture.cleanUp() }
        let id = try fixture.judge("https://docs.example")
        await fixture.runtime.processPending()

        let result = try #require(try fixture.store.response(id: id)?.result)
        #expect(result.decision == "deny")
        #expect(result.reason == WorkBlockJudge.listOnlyReason)
    }
}

@MainActor
private final class WorkBlockBrowserFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let now = Date(timeIntervalSince1970: 1_788_537_600)
    let store: BrowserNativeStore
    let workBlocks: WorkBlockCoordinator
    let runtime: BrowserNativeRuntime

    init() throws {
        self.store = BrowserNativeStore(directory: directory)
        try store.activate()
        self.workBlocks = WorkBlockCoordinator(store: WorkBlockStore(
            directory: directory.appendingPathComponent("blocks", isDirectory: true)
        ))
        self.runtime = BrowserNativeRuntime(
            store: store,
            coordinator: DocketBrowserPolicyCoordinator(
                credentials: DocketCredentialStore(secretStore: NoDocketCredentials())
            ),
            workBlocks: workBlocks
        )
    }

    /// Starts a block, publishes its policy and queues Chrome's question about `origin`.
    func judge(_ origin: String, title: String? = nil) throws -> UUID {
        try runtime.setEnforcementEnabled(true, at: Date())
        let profile = WorkBlockProfile(name: "Snorkel")
        workBlocks.startManualBlock(profile: profile, minutes: 25, at: Date())
        runtime.refreshWorkBlockPolicy(at: Date())
        let session = try #require(try store.readPolicy()?.policy?.sessionID)
        var json: [String: Any] = [
            "schemaVersion": "browser-host/1", "requestId": "judge", "type": "judge_destination",
            "sessionId": session.uuidString,
            "destination": ["origin": origin, "path": "/"]
        ]
        if let title { json["tabTitle"] = title }
        let request = try BrowserNativeRequest.decode(JSONSerialization.data(withJSONObject: json))
        return try store.enqueue(request, at: Date())
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@MainActor
private final class NoDocketCredentials: AccountSecretStoring {
    func data(for _: String) throws -> Data? {
        nil
    }

    func save(_: Data, for _: String) throws {}
    func delete(_: String) throws {}
}
