@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct WorkBlockCoordinatorTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeStore() -> WorkBlockStore {
        WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("work-blocks-\(UUID().uuidString)", isDirectory: true)
        )
    }

    private func snapshot(
        title: String = "Label 40 Snorkel tasks",
        healthy: Bool = true,
        at date: Date
    ) throws -> BrowserPolicySnapshot {
        try BrowserPolicySnapshot(
            schemaVersion: "browser-policy/1",
            sessionID: #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")),
            task: BrowserVisibleTask(id: "task-1", title: title),
            tracking: .running,
            scopes: [.validatedOrigin("https://docket.example")],
            grants: [],
            breakEndsAt: nil,
            connectionIsHealthy: healthy,
            generatedAt: date
        )
    }

    @Test func aRunningDocketTaskStartsADocketBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        let block = try #require(coordinator.currentPolicy(at: now)?.blocks.first)
        #expect(block.source == .docket)
        #expect(block.title == "Label 40 Snorkel tasks")
        #expect(block.plannedEnd == nil)
    }

    @Test func aFinishedDocketTaskEndsTheBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        coordinator.observeDocket(nil, at: now.addingTimeInterval(5))
        #expect(coordinator.currentPolicy(at: now.addingTimeInterval(6)) == nil)
    }

    @Test func anUnhealthyDocketConnectionKeepsTheBlock() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        try coordinator.observeDocket(snapshot(at: now), at: now)
        let later = now.addingTimeInterval(5)
        try coordinator.observeDocket(snapshot(healthy: false, at: later), at: later)
        #expect(coordinator.currentPolicy(at: later)?.state == .unhealthy)
    }

    @Test func withoutProfilesTheBrowserPolicyIsUnchanged() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let docket = try snapshot(at: now)
        coordinator.observeDocket(docket, at: now)
        #expect(coordinator.browserPolicy(from: docket, at: now) == docket)
        #expect(coordinator.browserPolicy(from: nil, at: now) == nil)
    }

    @Test func aMatchingProfileAddsItsSitesAndApps() throws {
        let coordinator = WorkBlockCoordinator(store: makeStore())
        let site = try BrowserDestinationScope.validatedOrigin("https://app.snorkel.ai")
        coordinator.saveProfile(WorkBlockProfile(
            name: "Snorkel",
            allowList: .init(applicationBundleIDs: ["com.apple.Terminal"], webScopes: [site])
        ))
        let docket = try snapshot(at: now)
        coordinator.observeDocket(docket, at: now)
        #expect(coordinator.currentPolicy(at: now)?.allowList.applicationBundleIDs == [
            "com.apple.Terminal"
        ])
        let browser = try #require(coordinator.browserPolicy(from: docket, at: now))
        #expect(browser.scopes == docket.scopes.union([site]))
    }

    @Test func profilesAndTheRunningBlockSurviveARestart() throws {
        let store = makeStore()
        let first = WorkBlockCoordinator(store: store)
        let profile = WorkBlockProfile(name: "Deep work", isDefault: true)
        first.saveProfile(profile)
        try first.observeDocket(snapshot(at: now), at: now)

        let second = WorkBlockCoordinator(store: store)
        #expect(second.profiles == [profile])
        #expect(second.currentPolicy(at: now.addingTimeInterval(1))?.blocks.first?
            .source == .docket)

        second.deleteProfile(id: profile.id)
        #expect(WorkBlockCoordinator(store: store).profiles.isEmpty)
    }
}
