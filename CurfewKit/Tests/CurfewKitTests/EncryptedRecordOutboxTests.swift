@testable import CurfewKit
import Foundation
import Testing

@Suite("Encrypted record outbox")
@MainActor
struct EncryptedRecordOutboxTests {
    @Test("A condition reuses one record with consecutive versions across restarts")
    func versionedUpdates() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("outbox.json")
        let writer = UUID()
        let id = UUID()
        let outbox = EncryptedRecordOutbox(url: url, writerDeviceID: writer)
        #expect(try !outbox.hasVersionedRecord(id))
        let first = try outbox.enqueueVersioned(recordID: id) { counter, version in
            Data("\(counter):\(version)".utf8)
        }
        #expect(first.encryptedRecord == Data("1:1".utf8))
        let retry = try outbox.enqueueVersioned(recordID: id) { _, _ in
            Issue.record("An outstanding record must not be replaced")
            return Data()
        }
        #expect(retry == first)
        try outbox.acknowledge(first)
        #expect(try EncryptedRecordOutbox(url: url, writerDeviceID: writer).hasVersionedRecord(id))
        enum Failure: Error { case seal }
        #expect(throws: Failure.seal) {
            try outbox.enqueueVersioned(recordID: id) { _, _ in throw Failure.seal }
        }
        _ = try outbox.enqueue(recordID: UUID()) { _ in Data("unrelated".utf8) }
        let restored = EncryptedRecordOutbox(url: url, writerDeviceID: writer)
        let second = try restored.enqueueVersioned(recordID: id) { counter, version in
            Data("\(counter):\(version)".utf8)
        }
        #expect(second.encryptedRecord == Data("3:2".utf8))
    }

    @Test("A forgotten record can be queued again, and the entries behind it keep their order")
    func forgottenRecord() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let outbox = EncryptedRecordOutbox(
            url: dir.appendingPathComponent("outbox.json"), writerDeviceID: UUID()
        )
        let id = UUID()
        let refused = try outbox.enqueueVersioned(recordID: id) { _, _ in Data("a".utf8) }
        let behind = try outbox.enqueueVersioned(recordID: UUID()) { _, _ in Data("b".utf8) }
        try outbox.forgetVersion(of: id)
        #expect(try outbox.pending() == [refused, behind])
        try outbox.acknowledge(refused)
        let again = try outbox.enqueueVersioned(recordID: id, newRecordOnly: true) {
            Data("\($0):\($1)".utf8)
        }
        #expect(again.encryptedRecord == Data("3:1".utf8))
        #expect(try outbox.pending() == [behind, again])
    }

    @Test("Retries keep ciphertext and the writer counter across restarts")
    func retryAndRestart() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("outbox.json")
        let writer = UUID()
        let id = UUID()
        let outbox = EncryptedRecordOutbox(url: url, writerDeviceID: writer)
        let first = try outbox.enqueue(recordID: id) { counter in Data("sealed-\(counter)".utf8) }
        #expect(first.counter == 1)
        let restored = EncryptedRecordOutbox(url: url, writerDeviceID: writer)
        let retry = try restored
            .enqueue(recordID: id) { _ in Issue.record("Retry must not reseal"); return Data() }
        #expect(retry == first)
        let second = try restored
            .enqueue(recordID: UUID()) { counter in Data("sealed-\(counter)".utf8) }
        #expect(second.counter == 2)
        #expect(throws: EncryptedRecordOutbox.OutboxError.outOfOrder) {
            try restored.acknowledge(second)
        }
        #expect(try restored.pending() == [first, second])
        let altered = EncryptedRecordOutbox.Entry(
            recordID: first.recordID,
            counter: first.counter,
            encryptedRecord: Data("changed".utf8)
        )
        #expect(throws: EncryptedRecordOutbox.OutboxError.outOfOrder) {
            try restored.acknowledge(altered)
        }
        try restored.acknowledge(first)
        #expect(try restored.pending() == [second])
        try restored.acknowledge(second)
        let third = try EncryptedRecordOutbox(url: url, writerDeviceID: writer)
            .enqueue(recordID: UUID()) { counter in Data("sealed-\(counter)".utf8) }
        #expect(third.counter == 3)
    }

    @Test("A failed seal and a different writer cannot mutate the queue")
    func rejectsInvalidWrites() throws {
        enum Failure: Error { case seal }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("outbox.json")
        let writer = UUID()
        let outbox = EncryptedRecordOutbox(url: url, writerDeviceID: writer)
        #expect(throws: Failure.seal) {
            try outbox.enqueue(recordID: UUID()) { _ in throw Failure.seal }
        }
        let first = try outbox.enqueue(recordID: UUID()) { _ in Data("ciphertext".utf8) }
        #expect(first.counter == 1)
        #expect(throws: EncryptedRecordOutbox.OutboxError.wrongWriter) {
            try EncryptedRecordOutbox(url: url, writerDeviceID: UUID()).pending()
        }
        #expect(try outbox.pending() == [first])
    }

    @Test("The sender preserves order and keeps the failed record for retry")
    func sendOrder() async throws {
        enum Failure: Error { case offline }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let outbox = EncryptedRecordOutbox(
            url: dir.appendingPathComponent("outbox.json"),
            writerDeviceID: UUID()
        )
        let first = try outbox.enqueue(recordID: UUID()) { _ in Data("one".utf8) }
        let second = try outbox.enqueue(recordID: UUID()) { _ in Data("two".utf8) }
        let sender = EncryptedRecordOutboxSender(outbox: outbox)
        var attempted: [Int] = []
        await #expect(throws: Failure.offline) {
            try await sender.flush { entry in
                attempted.append(entry.counter)
                if entry == second {
                    throw Failure.offline
                }
            }
        }
        #expect(attempted == [first.counter, second.counter])
        #expect(try outbox.pending() == [second])
        try await sender.flush { entry in attempted.append(entry.counter) }
        #expect(attempted == [first.counter, second.counter, second.counter])
        #expect(try outbox.pending().isEmpty)
    }
}
