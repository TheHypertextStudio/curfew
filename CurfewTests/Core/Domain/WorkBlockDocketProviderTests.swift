@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct WorkBlockDocketProviderTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(
        sessionID: UUID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
        title: String = "Ship Curfew",
        description: String? = "Finish sync",
        healthy: Bool = true,
        at date: Date
    ) throws -> BrowserPolicySnapshot {
        try BrowserPolicySnapshot(
            schemaVersion: "browser-policy/1",
            sessionID: sessionID,
            task: BrowserVisibleTask(id: "task-1", title: title, description: description),
            tracking: .running,
            scopes: [.validatedOrigin("https://docket.example")],
            grants: [],
            breakEndsAt: nil,
            connectionIsHealthy: healthy,
            generatedAt: date
        )
    }

    @Test func conformsToProviderContract() {
        let provider: any WorkBlockProvider = WorkBlockDocketProvider(
            activeKeys: { [] },
            apply: { _ in true }
        )
        #expect(provider.providerID == "docket")
        #expect(provider.displayName == "Docket")
    }

    @Test func runningTaskEmitsStartedThenHealthy() throws {
        var emitted: [WorkBlockProviderEvent] = []
        let provider = WorkBlockDocketProvider(
            activeKeys: { [] },
            apply: { emitted.append($0); return true }
        )
        let snap = try snapshot(at: now)
        provider.observe(snap, at: now)
        #expect(emitted.count == 2)
        #expect(emitted[0].kind == .started)
        #expect(emitted[0].provider == "docket")
        #expect(emitted[0].key == snap.sessionID.uuidString)
        #expect(emitted[0].context == .docketTask(title: "Ship Curfew", description: "Finish sync"))
        #expect(emitted[1].kind == .health)
        #expect(emitted[1].healthy == true)
    }

    @Test func sameSessionEmitsContextUpdatedInsteadOfStarted() throws {
        let snap = try snapshot(title: "Updated title", description: "New notes", at: now)
        var emitted: [WorkBlockProviderEvent] = []
        let provider = WorkBlockDocketProvider(
            activeKeys: { [snap.sessionID.uuidString] },
            apply: { emitted.append($0); return true }
        )
        provider.observe(snap, at: now.addingTimeInterval(5))
        #expect(emitted.map(\.kind) == [.contextUpdated, .health])
        #expect(emitted[0].context == .docketTask(title: "Updated title", description: "New notes"))
    }

    @Test func switchingTasksEndsOldAndStartsNew() throws {
        let oldID = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000A1"))
        let newID = try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000B2"))
        var emitted: [WorkBlockProviderEvent] = []
        let provider = WorkBlockDocketProvider(
            activeKeys: { [oldID.uuidString] },
            apply: { emitted.append($0); return true }
        )
        try provider.observe(snapshot(sessionID: newID, at: now), at: now)
        #expect(emitted.map(\.kind) == [.ended, .started, .health])
        #expect(emitted[0].key == oldID.uuidString)
        #expect(emitted[1].key == newID.uuidString)
    }

    @Test func nilSnapshotEndsAllActiveKeysAndMarksHealthy() {
        var emitted: [WorkBlockProviderEvent] = []
        let provider = WorkBlockDocketProvider(
            activeKeys: { ["k1", "k2"] },
            apply: { emitted.append($0); return true }
        )
        provider.observe(nil, at: now)
        #expect(emitted.map(\.kind) == [.ended, .ended, .health])
        #expect(emitted[0].key == "k1")
        #expect(emitted[1].key == "k2")
        #expect(emitted[2].healthy == true)
    }

    @Test func unhealthySnapshotKeepsActiveBlockAndMarksUnhealthy() throws {
        let snap = try snapshot(healthy: false, at: now)
        var emitted: [WorkBlockProviderEvent] = []
        let provider = WorkBlockDocketProvider(
            activeKeys: { [snap.sessionID.uuidString] },
            apply: { emitted.append($0); return true }
        )
        provider.observe(snap, at: now)
        #expect(emitted.map(\.kind) == [.contextUpdated, .health])
        #expect(emitted[1].healthy == false)
    }
}
