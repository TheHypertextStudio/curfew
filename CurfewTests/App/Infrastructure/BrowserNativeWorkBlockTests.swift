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
