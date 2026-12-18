@testable import CurfewKit
import Foundation
import Testing

struct WorkBlockTamperTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func engineWithBlock(until end: Date? = nil) -> WorkBlockEngine {
        var engine = WorkBlockEngine()
        engine.submit(WorkBlockObservation(
            source: .docket, key: "task-1", title: "Write the deck",
            start: now.addingTimeInterval(-600), plannedEnd: end,
            allowList: .init(), observedAt: now.addingTimeInterval(-600)
        ))
        return engine
    }

    @Test func aStaleHeartbeatDuringABlockRequestsARelaunch() {
        var guardian = WorkBlockGuard()
        let stale = WorkBlockGuard.heartbeatTimeout + 1
        #expect(guardian.decide(blockRunning: true, heartbeatAge: stale, at: now) == .relaunchApp)
    }

    @Test func aStaleHeartbeatOutsideABlockDoesNothing() {
        var guardian = WorkBlockGuard()
        #expect(guardian.decide(blockRunning: false, heartbeatAge: .infinity, at: now) == .none)
    }

    @Test func aFreshHeartbeatDuringABlockDoesNothing() {
        var guardian = WorkBlockGuard()
        #expect(guardian.decide(blockRunning: true, heartbeatAge: 5, at: now) == .none)
    }

    @Test func relaunchRequestsAreSpacedOut() {
        var guardian = WorkBlockGuard()
        #expect(guardian
            .decide(blockRunning: true, heartbeatAge: .infinity, at: now) == .relaunchApp)
        #expect(guardian.decide(
            blockRunning: true,
            heartbeatAge: .infinity,
            at: now.addingTimeInterval(5)
        ) == .none)
        let later = now.addingTimeInterval(WorkBlockGuard.relaunchSpacing)
        #expect(guardian
            .decide(blockRunning: true, heartbeatAge: .infinity, at: later) == .relaunchApp)
    }

    @Test func aRunningBlockSurvivesARestart() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamper-\(UUID().uuidString)", isDirectory: true)
        let engine = engineWithBlock(until: now.addingTimeInterval(3600))
        try WorkBlockStore(directory: directory).saveEngine(engine)
        let reloaded = WorkBlockStore(directory: directory)
        #expect(reloaded.loadEngine() == engine)
        #expect(reloaded.hasRunningBlock(at: now))
        #expect(!reloaded.hasRunningBlock(at: now.addingTimeInterval(3601)))
    }

    @Test func breakGlassEndsRunningBlocksAndTheirSourcesCannotRestartThem() {
        var engine = engineWithBlock()
        engine.honorBreakGlass(issuedAt: now)
        #expect(engine.policy(at: now) == nil)
        // Docket keeps reporting the same task, which started before the release.
        engine.submit(WorkBlockObservation(
            source: .docket, key: "task-1", title: "Write the deck",
            start: now.addingTimeInterval(-600), plannedEnd: nil,
            allowList: .init(), observedAt: now.addingTimeInterval(15)
        ))
        #expect(engine.policy(at: now.addingTimeInterval(15)) == nil)
        // A task started after the release starts a new block.
        engine.submit(WorkBlockObservation(
            source: .docket, key: "task-2", title: "Next task",
            start: now.addingTimeInterval(60), plannedEnd: nil,
            allowList: .init(), observedAt: now.addingTimeInterval(60)
        ))
        #expect(engine.policy(at: now.addingTimeInterval(61))?.blocks.first?.key == "task-2")
    }

    @Test func theAppHeartbeatAgesFromItsLastTouch() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heartbeat-\(UUID().uuidString)", isDirectory: true)
        let heartbeat = WorkBlockHeartbeat(directory: directory)
        #expect(heartbeat.age(at: now) == .infinity)
        heartbeat.touch(at: now)
        #expect(abs(heartbeat.age(at: now.addingTimeInterval(20)) - 20) < 1)
    }
}
