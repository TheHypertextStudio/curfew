@testable import CurfewKit
import Foundation
import Testing

struct CurfewObservedStatusTests {
    @Test("A standby process cannot replace a live lock owner's observation")
    func standbyCannotClobberOwner() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-status-owner-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CurfewObservedStatusStore(
            fileURL: directory.appendingPathComponent("status.json")
        )
        let owner = CurfewObservedStatusPublisher(
            store: store, writerPID: 100, isWriterAlive: { _ in true }
        )
        let standby = CurfewObservedStatusPublisher(
            store: store, writerPID: 101, isWriterAlive: { _ in true }
        )
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let lock = CurfewEvaluation.locked(
            lockDate: now, unlockDate: now.addingTimeInterval(300)
        )

        try owner.publish(
            evaluation: lock, observedAt: now,
            enforcementRunning: true, ownsLockout: true
        )
        try standby.publish(
            evaluation: lock, observedAt: now.addingTimeInterval(1),
            enforcementRunning: true, ownsLockout: false
        )

        #expect(store.loadFresh(at: now.addingTimeInterval(1), isWriterAlive: { _ in true })?.phase
            == "locked")
    }

    @Test("Degraded protection cannot be reported as an enforced lock")
    func degradedLockIsUnavailable() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let status = CurfewObservedStatus(
            evaluation: .locked(lockDate: now, unlockDate: now.addingTimeInterval(300)),
            observedAt: now, enforcementRunning: true, ownsLockout: true,
            protectionHealthy: false
        )

        #expect(status.phase == "unknown")
        #expect(status.unavailableReason == "enforcement_degraded")
        #expect(status.unlockDate == nil)
    }

    @Test("Hours-based observations retain their configured countdown mode")
    func hoursModeIsObserved() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let status = CurfewObservedStatus(
            evaluation: .locked(
                lockDate: now, unlockDate: now.addingTimeInterval(300), trigger: .hours
            ),
            observedAt: now, enforcementRunning: true, ownsLockout: true,
            mode: .hours
        )

        #expect(status.mode == "hours")
        #expect(status.trigger == "hours")
    }

    @Test("Owned durable lock is reported from observed state")
    func ownedLockIsObserved() {
        let started = Date(timeIntervalSince1970: 1_780_000_000)
        let ends = started.addingTimeInterval(300)
        let status = CurfewObservedStatus(
            evaluation: .locked(lockDate: started, unlockDate: ends),
            observedAt: started.addingTimeInterval(10),
            enforcementRunning: true,
            ownsLockout: true
        )

        #expect(status.phase == "locked")
        #expect(status.unlockDate == ends)
        #expect(status.minutesRemaining == 0)
    }

    @Test("Disarmed and standby builds do not claim a predicted lock")
    func inactiveBuildDoesNotClaimLock() {
        let started = Date(timeIntervalSince1970: 1_780_000_000)
        let predicted = CurfewEvaluation.locked(
            lockDate: started,
            unlockDate: started.addingTimeInterval(300)
        )

        let disarmed = CurfewObservedStatus(
            evaluation: predicted,
            observedAt: started,
            enforcementRunning: false,
            ownsLockout: false
        )
        let standby = CurfewObservedStatus(
            evaluation: predicted,
            observedAt: started,
            enforcementRunning: true,
            ownsLockout: false
        )

        #expect(disarmed.phase == "unknown")
        #expect(standby.phase == "unknown")
        #expect(disarmed.unlockDate == nil)
        #expect(standby.unlockDate == nil)
        #expect(disarmed.minutesRemaining == nil)
        #expect(standby.minutesRemaining == nil)
        #expect(disarmed.availabilityDescription == "Curfew is off.")
        #expect(standby
            .availabilityDescription ==
            "Another Curfew app is enforcing; this build is standing by.")
    }

    @Test("Fresh observations survive a real file round trip and stale ones expire")
    func freshFileRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-observed-status-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CurfewObservedStatusStore(
            fileURL: directory.appendingPathComponent("status.json")
        )
        let started = Date(timeIntervalSince1970: 1_780_000_000)
        let status = CurfewObservedStatus(
            evaluation: .locked(
                lockDate: started,
                unlockDate: started.addingTimeInterval(300)
            ),
            observedAt: started,
            enforcementRunning: true,
            ownsLockout: true
        )

        try store.save(status)

        #expect(store.loadFresh(at: started.addingTimeInterval(30)) == status)
        #expect(store.loadFresh(at: started.addingTimeInterval(61)) == nil)
    }

    @Test("Publisher refreshes a changed phase immediately without writing every tick")
    func phaseChangePublishesImmediately() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-status-publisher-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CurfewObservedStatusStore(
            fileURL: directory.appendingPathComponent("status.json")
        )
        let publisher = CurfewObservedStatusPublisher(store: store)
        let started = Date(timeIntervalSince1970: 1_780_000_000)
        let lock = CurfewEvaluation.locked(
            lockDate: started,
            unlockDate: started.addingTimeInterval(300)
        )

        try publisher.publish(
            evaluation: lock,
            observedAt: started,
            enforcementRunning: true,
            ownsLockout: true
        )
        try publisher.publish(
            evaluation: lock,
            observedAt: started.addingTimeInterval(1),
            enforcementRunning: true,
            ownsLockout: true
        )
        #expect(store.loadFresh(at: started.addingTimeInterval(1))?.observedAt == started)

        try publisher.publish(
            evaluation: lock,
            observedAt: started.addingTimeInterval(2),
            enforcementRunning: false,
            ownsLockout: false
        )
        #expect(store.loadFresh(at: started.addingTimeInterval(2))?.phase == "unknown")
        #expect(store.loadFresh(at: started.addingTimeInterval(2))?.observedAt
            == started.addingTimeInterval(2))
    }

    @Test("Unchanged ticks inside refreshInterval skip lock and disk reads")
    func unchangedTicksWithinRefreshIntervalSkipDisk() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-status-fastpath-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("status.json")
        let lockURL = fileURL.appendingPathExtension("lock")
        let store = CurfewObservedStatusStore(fileURL: fileURL)
        let publisher = CurfewObservedStatusPublisher(store: store, refreshInterval: 15)
        let started = Date(timeIntervalSince1970: 1_780_000_000)
        let lock = CurfewEvaluation.locked(
            lockDate: started,
            unlockDate: started.addingTimeInterval(300)
        )

        try publisher.publish(
            evaluation: lock,
            observedAt: started,
            enforcementRunning: true,
            ownsLockout: true
        )
        try FileManager.default.removeItem(at: lockURL)

        try publisher.publish(
            evaluation: lock,
            observedAt: started.addingTimeInterval(5),
            enforcementRunning: true,
            ownsLockout: true
        )
        #expect(!FileManager.default.fileExists(atPath: lockURL.path))
    }
}

struct CurfewObservedStatusStructuredTests {
    @Test("Structured status preserves health, override end, and active gate in compact JSON")
    func structuredPayloadRoundTripsHealthOverrideAndGate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-status-structured-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("status.json")
        let store = CurfewObservedStatusStore(fileURL: fileURL)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let overrideEnd = now.addingTimeInterval(900)
        let status = CurfewObservedStatus(
            evaluation: CurfewEvaluation(
                phase: .working,
                warningStage: .none,
                minutesRemaining: 15,
                canRequestExtension: false,
                lockDate: overrideEnd,
                unlockDate: now.addingTimeInterval(3600)
            ),
            observedAt: now,
            enforcementRunning: true,
            ownsLockout: true,
            protectionHealthy: true,
            overrideEndsAt: overrideEnd,
            activeGate: "sunrise"
        )

        try store.save(status)
        let data = try Data(contentsOf: fileURL)
        #expect(data.count < 600)

        let loaded = try #require(store.loadFresh(at: now))
        #expect(loaded.health == CurfewObservedStatus.Health(status: "healthy", code: nil))
        #expect(loaded.overrideEndsAt == overrideEnd)
        #expect(loaded.activeGate == "sunrise")
        #expect(loaded.remainingSeconds == 900)
    }

    @Test("Publisher emits immediately on health code, paused state, or active gate transitions")
    func degradedAndPausedHealthPublishImmediately() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-status-health-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CurfewObservedStatusStore(
            fileURL: directory.appendingPathComponent("status.json")
        )
        let publisher = CurfewObservedStatusPublisher(store: store, refreshInterval: 15)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let working = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 30,
            canRequestExtension: false, lockDate: nil, unlockDate: nil
        )

        try publisher.publish(
            evaluation: working,
            observedAt: now,
            enforcementRunning: true,
            ownsLockout: true,
            protectionHealthy: false,
            healthCode: "no_accessibility"
        )
        let degraded = try #require(store.loadFresh(at: now.addingTimeInterval(1)))
        #expect(degraded.health == CurfewObservedStatus.Health(
            status: "degraded", code: "no_accessibility"
        ))

        try publisher.publish(
            evaluation: working,
            observedAt: now.addingTimeInterval(2),
            enforcementRunning: true,
            ownsLockout: true,
            protectionHealthy: false,
            maintenancePaused: true,
            activeGate: "evening"
        )
        let paused = try #require(store.loadFresh(at: now.addingTimeInterval(2)))
        #expect(paused.health == CurfewObservedStatus.Health(
            status: "paused", code: "maintenance_paused"
        ))
        #expect(paused.activeGate == "evening")
    }
}
