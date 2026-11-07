@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment occurrence identity")
struct CommitmentOccurrenceStoreTests {
    private let start = Date(timeIntervalSince1970: 1_793_635_200)

    @Test("Reservation alone does not authorize background verification")
    func explicitVerificationAuthorization() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("occurrences.json")
        let store = CommitmentOccurrenceStore(url: url)
        let occurrence = try store.activate(
            goalID: UUID(), revision: 1, startsAt: start, endsAt: start.addingTimeInterval(3600),
            verifierDeviceID: UUID()
        )
        #expect(!occurrence.verificationAuthorized)
        try store.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        #expect(try CommitmentOccurrenceStore(url: url).load().first?
            .verificationAuthorized == true)
        try store.setVerificationAuthorized(false, occurrenceID: occurrence.occurrenceID)
        #expect(try store.load().first?.verificationAuthorized == false)
    }

    @Test("An activation keeps its occurrence and condition identities across retries and restarts")
    func stableIdentity() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("occurrences.json")
        let goal = UUID()
        let verifier = UUID()
        let store = CommitmentOccurrenceStore(url: url)
        let first = try store.activate(
            goalID: goal, revision: 1, startsAt: start, endsAt: start.addingTimeInterval(3600),
            verifierDeviceID: verifier
        )
        let next = try CommitmentOccurrenceStore(url: url).activate(
            goalID: goal, revision: 1, startsAt: start, endsAt: start.addingTimeInterval(3600),
            verifierDeviceID: verifier
        )
        #expect(first == next)
        #expect(first.occurrenceID != first.conditionID)
        #expect(throws: CommitmentOccurrenceStore.StoreError.conflict) {
            try store.activate(
                goalID: goal, revision: 1, startsAt: start, endsAt: start.addingTimeInterval(3600),
                verifierDeviceID: UUID()
            )
        }
        let later = try store.activate(
            goalID: goal, revision: 1, startsAt: start.addingTimeInterval(86400),
            endsAt: start.addingTimeInterval(90000), verifierDeviceID: verifier
        )
        #expect(later.occurrenceID != first.occurrenceID)
        #expect(later.conditionID != first.conditionID)
    }

    @Test("Invalid or overlapping activations cannot change the saved authority")
    func invalidActivation() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CommitmentOccurrenceStore(url: dir.appendingPathComponent("occurrences.json"))
        let goal = UUID()
        let device = UUID()
        #expect(throws: CommitmentOccurrenceStore.StoreError.invalidData) {
            try store.activate(
                goalID: goal,
                revision: 1,
                startsAt: start,
                endsAt: start,
                verifierDeviceID: device
            )
        }
        let first = try store.activate(
            goalID: goal, revision: 1, startsAt: start, endsAt: start.addingTimeInterval(3600),
            verifierDeviceID: device
        )
        #expect(throws: CommitmentOccurrenceStore.StoreError.conflict) {
            try store.activate(
                goalID: goal, revision: 2, startsAt: start.addingTimeInterval(1800),
                endsAt: start.addingTimeInterval(7200), verifierDeviceID: device
            )
        }
        #expect(try store.load() == [first])
    }
}
