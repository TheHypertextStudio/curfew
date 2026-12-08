@testable import CurfewKit
import Foundation
import Testing

@Suite("Background commitment verification")
@MainActor
struct CommitmentVerificationSchedulerTests {
    @Test("Only authorized active occurrences for this verifier refresh on a bounded schedule")
    func authorizedOccurrences() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CommitmentOccurrenceStore(url: dir.appendingPathComponent("occurrences.json"))
        let now = Date(timeIntervalSince1970: 1_793_635_200)
        let device = UUID()
        func reserve(_ start: Date, _ verifier: UUID) throws -> CommitmentOccurrenceStore
            .Occurrence {
            try store.activate(
                goalID: UUID(),
                revision: 1,
                startsAt: start,
                endsAt: start.addingTimeInterval(3600),
                verifierDeviceID: verifier
            )
        }
        let authorized = try reserve(now, device)
        let disabled = try reserve(now, device)
        let other = try reserve(now, UUID())
        let future = try reserve(now.addingTimeInterval(600), device)
        for occurrence in [authorized, other, future] {
            try store.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        }
        let scheduler = CommitmentVerificationScheduler(occurrences: store)
        var published: [UUID] = []
        func tick(_ date: Date) async throws {
            _ = try await scheduler
                .refresh(deviceID: device, at: date) { id in published.append(id) }
        }
        try await tick(now)
        try await tick(now.addingTimeInterval(299))
        #expect(published == [authorized.occurrenceID])
        try await tick(now.addingTimeInterval(300))
        #expect(published == [authorized.occurrenceID, authorized.occurrenceID])
        try store.setVerificationAuthorized(false, occurrenceID: authorized.occurrenceID)
        try await tick(now.addingTimeInterval(600))
        #expect(published.last == future.occurrenceID)
        #expect(!published.contains(disabled.occurrenceID))
        #expect(!published.contains(other.occurrenceID))
    }

    @Test("Failures retry without stopping other checks and a clock rollback permits a refresh")
    func retriesAndClockRollback() async throws {
        enum Offline: Error { case unavailable }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CommitmentOccurrenceStore(url: dir.appendingPathComponent("occurrences.json"))
        let now = Date(timeIntervalSince1970: 1_793_635_200)
        let device = UUID()
        let first = try store.activate(
            goalID: UUID(),
            revision: 1,
            startsAt: now.addingTimeInterval(-60),
            endsAt: now.addingTimeInterval(3600),
            verifierDeviceID: device
        )
        let second = try store.activate(
            goalID: UUID(),
            revision: 1,
            startsAt: now.addingTimeInterval(-60),
            endsAt: now.addingTimeInterval(3600),
            verifierDeviceID: device
        )
        for item in [first, second] {
            try store.setVerificationAuthorized(true, occurrenceID: item.occurrenceID)
        }
        let scheduler = CommitmentVerificationScheduler(occurrences: store)
        var checked: [UUID] = []
        let failed = try await scheduler.refresh(deviceID: device, at: now) { id in
            checked.append(id)
            if id == first.occurrenceID {
                throw Offline.unavailable
            }
        }
        #expect(failed == 1)
        #expect(Set(checked) == Set([first.occurrenceID, second.occurrenceID]))
        checked = []
        let waiting = try await scheduler
            .refresh(deviceID: device, at: now.addingTimeInterval(15)) { checked.append($0) }
        #expect(waiting == 1)
        #expect(checked.isEmpty)
        checked = []
        let recovered = try await scheduler
            .refresh(deviceID: device, at: now.addingTimeInterval(60)) { checked.append($0) }
        #expect(recovered == 0)
        #expect(checked == [first.occurrenceID])
        checked = []
        _ = try await scheduler
            .refresh(deviceID: device, at: now.addingTimeInterval(-1)) { checked.append($0) }
        #expect(Set(checked) == Set([first.occurrenceID, second.occurrenceID]))
    }

    @Test("A withdrawn window no longer contributes a verifier failure")
    func withdrawnFailure() async throws {
        enum Offline: Error { case unavailable }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CommitmentOccurrenceStore(url: dir.appendingPathComponent("occurrences.json"))
        let now = Date(timeIntervalSince1970: 1_793_635_200)
        let device = UUID()
        let occurrence = try store.activate(
            goalID: UUID(), revision: 1, startsAt: now,
            endsAt: now.addingTimeInterval(3600), verifierDeviceID: device
        )
        try store.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        let scheduler = CommitmentVerificationScheduler(occurrences: store)
        let failed = try await scheduler.refresh(deviceID: device, at: now) { _ in
            throw Offline.unavailable
        }
        #expect(failed == 1)
        try store.setVerificationAuthorized(false, occurrenceID: occurrence.occurrenceID)
        let afterWithdrawal = try await scheduler.refresh(deviceID: device, at: now) { _ in
            Issue.record("A withdrawn occurrence must not be checked")
        }
        #expect(afterWithdrawal == 0)
    }

    @Test("A newer result retries promptly while an older result awaits acknowledgement")
    func pendingResultRetry() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CommitmentOccurrenceStore(url: dir.appendingPathComponent("occurrences.json"))
        let now = Date(timeIntervalSince1970: 1_793_635_200)
        let device = UUID()
        let occurrence = try store.activate(
            goalID: UUID(), revision: 1, startsAt: now,
            endsAt: now.addingTimeInterval(3600), verifierDeviceID: device
        )
        try store.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        let scheduler = CommitmentVerificationScheduler(occurrences: store)
        let failed = try await scheduler.refresh(deviceID: device, at: now) { _ in
            throw EncryptedRecordOutbox.OutboxError.pendingRecord
        }
        #expect(failed == 1)
        var checks = 0
        let recovered = try await scheduler.refresh(
            deviceID: device,
            at: now.addingTimeInterval(15)
        ) { _ in
            checks += 1
        }
        #expect(checks == 1)
        #expect(recovered == 0)
    }
}
