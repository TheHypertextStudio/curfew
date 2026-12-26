@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

/// Early unlocks as the account carries them, through the outbox they share
/// with the schedule and morning records.
@MainActor
extension NativeAccountSyncTransportTests {
    private static let evening = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Reading

    func testAnotherDevicesEarlyUnlockIsReported() async throws {
        let snapshot = try await unlockSnapshot()
        XCTAssertEqual(snapshot.unlocks.map(\.reason), ["The deploy is failing."])
        XCTAssertEqual(snapshot.recordIDs, Set(snapshot.unlocks.map(\.id)))
    }

    func testAnEarlyUnlockThatDoesNotVerifyIsIgnoredButCountsAsWritten() async throws {
        for snapshot in try await [
            unlockSnapshot(isEnrolled: false), unlockSnapshot(signsWithOwnKey: false),
            unlockSnapshot(recordEpoch: 2), unlockSnapshot(sealsUnderItsOwnID: false)
        ] {
            XCTAssertEqual(snapshot.unlocks, [])
            XCTAssertEqual(snapshot.recordIDs.count, 1)
        }
    }

    // MARK: - Writing

    func testPublisherQueuesEachUnlockOnceEvenAfterAcceptance() throws {
        let sender = try makeSender()
        XCTAssertTrue(try sender.publisher.enqueue([sender.unlock], enrollment: sender.enrollment))
        XCTAssertFalse(try sender.publisher.enqueue([sender.unlock], enrollment: sender.enrollment))
        let entry = try XCTUnwrap(sender.outbox.pending().first)
        XCTAssertEqual(entry.recordID, sender.unlock.id)
        let record = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self, from: entry.encryptedRecord
        )
        XCTAssertEqual(record.namespace, .unlocks)
        XCTAssertEqual(record.version, 1)
        try sender.outbox.acknowledge(entry)
        XCTAssertFalse(try sender.publisher.enqueue([sender.unlock], enrollment: sender.enrollment))
    }

    func testAnUnlockAlreadyOnTheAccountDoesNotHoldUpLaterRecords() async throws {
        let sender = try makeSender()
        // Another device wrote the same unlock, so its bytes differ from ours.
        let writer = try otherDevice(sharing: sender.fixture.secrets, of: sender.fixture.deviceID)
        let written = try JSONEncoder().encode([seal(sender.unlock, by: UUID(), keys: writer)])
        let posted = try await flush(sender, refusingUnlocksWith: 409, account: written)

        XCTAssertEqual(posted, [.unlocks, .campaigns])
        XCTAssertEqual(try sender.outbox.pending(), [])
        XCTAssertTrue(try sender.outbox.hasVersionedRecord(sender.unlock.id))
    }

    func testAServiceThatRefusesUnlocksDoesNotHoldUpLaterRecords() async throws {
        let sender = try makeSender()
        let posted = try await flush(sender, refusingUnlocksWith: 400, account: Data("[]".utf8))

        XCTAssertEqual(posted, [.unlocks, .campaigns])
        XCTAssertEqual(try sender.outbox.pending(), [])
        XCTAssertFalse(
            try sender.outbox.hasVersionedRecord(sender.unlock.id),
            "It is offered again once the service accepts unlocks"
        )
    }

    func testALongHistoryDoesNotHoldUpAMorningRelease() throws {
        let sender = try makeSender()
        let keyStore = AccountDeviceKeyStore(secretStore: sender.fixture.secrets)
        let reflections = (0 ..< 30).map { day in
            Reflection(
                timestamp: Self.evening.addingTimeInterval(Double(day) * 86400), gate: .evening,
                answers: []
            )
        }
        let unlocks = (0 ..< 30).map { day in
            EarlyUnlock(
                id: UUID(), kind: .lock, reason: "Day \(day)",
                startsAt: Self.evening.addingTimeInterval(Double(day) * 86400), durationMinutes: 30
            )
        }
        XCTAssertTrue(
            try CheckpointSyncPublisher(keyStore: keyStore, outboxURL: sender.url)
                .enqueue(reflections, enrollment: sender.enrollment)
        )
        XCTAssertTrue(
            try sender.publisher.enqueue(unlocks, enrollment: sender.enrollment),
            "Waiting reflections leave room for early unlocks"
        )
        try MorningReleasePublisher(keyStore: keyStore, outboxURL: sender.url).enqueue(
            MorningRelease(releasedAt: Self.evening, kind: .satisfied),
            enrollment: sender.enrollment
        )

        let namespaces = try sender.outbox.pending().map {
            try JSONDecoder().decode(
                CurfewProtocols.EncryptedRecord.self, from: $0.encryptedRecord
            ).namespace
        }
        XCTAssertEqual(namespaces.count { $0 == .checkpointEntries }, 10)
        XCTAssertEqual(namespaces.count { $0 == .unlocks }, 10)
        XCTAssertEqual(namespaces.count, 21)
        XCTAssertEqual(namespaces.last, .campaigns)
    }

    func testARefusedReflectionDoesNotHoldUpLaterRecords() async throws {
        let sender = try makeSender()
        let reflection = Reflection(timestamp: Self.evening, gate: .evening, answers: [])
        _ = try CheckpointSyncPublisher(
            keyStore: AccountDeviceKeyStore(secretStore: sender.fixture.secrets),
            outboxURL: sender.url
        ).enqueue([reflection], enrollment: sender.enrollment)
        let posted = try await flush(sender, refusingUnlocksWith: 400, account: Data("[]".utf8))

        XCTAssertEqual(posted, [.checkpointEntries, .unlocks, .campaigns])
        XCTAssertEqual(try sender.outbox.pending(), [])
        XCTAssertFalse(try sender.outbox.hasVersionedRecord(reflection.id))
    }

    // MARK: - Fixtures

    private struct Sender {
        let url: URL
        let fixture: (deviceID: UUID, secrets: NativeTransportMemorySecretStore)
        let publisher: UnlockSyncPublisher
        let outbox: EncryptedRecordOutbox
        let enrollment: CurfewKit.AccountDeviceEnrollment
        let unlock: EarlyUnlock
    }

    /// Uses the outbox the transport drains, which the test host keeps in a temporary home.
    private func makeSender() throws -> Sender {
        let url = SharedPaths.applicationSupport
            .appendingPathComponent("encrypted-record-outbox.json")
        try? FileManager.default.removeItem(at: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let fixture = try makeFixture(accessToken: "resource-bound-access-token")
        return Sender(
            url: url,
            fixture: fixture,
            publisher: UnlockSyncPublisher(
                keyStore: AccountDeviceKeyStore(secretStore: fixture.secrets), outboxURL: url
            ),
            outbox: EncryptedRecordOutbox(url: url, writerDeviceID: fixture.deviceID),
            enrollment: .init(
                deviceID: fixture.deviceID, keyEpoch: 1, enrolledAt: Self.evening
            ),
            unlock: Self.unlock
        )
    }

    private static let unlock = EarlyUnlock(
        id: UUID(uuidString: "11111111-2222-4333-8444-555555555555")!, kind: .lock,
        reason: "The deploy is failing.", startsAt: evening, durationMinutes: 30
    )

    /// Sends an unlock and then a morning release. Returns what reached the service.
    private func flush(
        _ sender: Sender, refusingUnlocksWith status: Int, account: Data
    ) async throws -> [CurfewProtocols.EncryptedRecordNamespace] {
        _ = try sender.publisher.enqueue([sender.unlock], enrollment: sender.enrollment)
        try MorningReleasePublisher(
            keyStore: AccountDeviceKeyStore(secretStore: sender.fixture.secrets)
        ).enqueue(
            MorningRelease(releasedAt: Self.evening, kind: .satisfied),
            enrollment: sender.enrollment
        )
        let events = NativeTransportEventRecorder()
        NativeTransportURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/sync/records"): return (200, account)
            case ("POST", "/sync/records"):
                let body = try Self.requestBody(request)
                let record = try JSONDecoder().decode(
                    CurfewProtocols.EncryptedRecord.self, from: body
                )
                events.append(record.namespace.rawValue)
                guard ![.unlocks, .checkpointEntries].contains(record.namespace) else {
                    return (status, Data())
                }
                return try (201, CurfewProtocols.EncryptedRecordAcceptance(
                    epochDisposition: .current, record: record, signatureDisposition: .valid,
                    versionDisposition: .nextVersion, writerDisposition: .monotonic
                ).jsonData())
            default: return try Self.pollingResponse(for: request)
            }
        }
        defer { NativeTransportURLProtocol.handler = nil }
        let transport = makeTransport(secrets: sender.fixture.secrets, now: { Self.evening })
        await transport.pollOnce(deviceID: sender.fixture.deviceID)
        return events.values.compactMap(CurfewProtocols.EncryptedRecordNamespace.init(rawValue:))
    }

    /// Reads one account holding a single unlock written by another device.
    private func unlockSnapshot(
        isEnrolled: Bool = true, signsWithOwnKey: Bool = true, recordEpoch: Int = 1,
        sealsUnderItsOwnID: Bool = true
    ) async throws -> AccountUnlockSnapshot {
        let fixture = try makeFixture(accessToken: "resource-bound-access-token")
        let own = try XCTUnwrap(
            AccountDeviceKeyStore(secretStore: fixture.secrets).load(deviceID: fixture.deviceID)
        )
        let writerKeys = try otherDevice(sharing: fixture.secrets, of: fixture.deviceID)
        let writer = UUID()
        let record = try seal(
            Self.unlock, by: writer, keys: signsWithOwnKey ? writerKeys : own, epoch: recordEpoch,
            recordID: sealsUnderItsOwnID ? Self.unlock.id : UUID()
        )
        var peers = [peer(fixture.deviceID, keys: own)]
        if isEnrolled {
            peers.append(peer(writer, keys: writerKeys))
        }
        let recordData = try JSONEncoder().encode([record])
        let peerData = try JSONEncoder().encode(peers)
        NativeTransportURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/sync/records"): return (200, recordData)
            case ("GET", "/sync/devices"): return (200, peerData)
            case ("PUT", let path?) where path.hasSuffix("/root-key-envelope"):
                return (204, Data())
            default: return try Self.pollingResponse(for: request)
            }
        }
        defer { NativeTransportURLProtocol.handler = nil }
        let transport = makeTransport(secrets: fixture.secrets, now: { Self.evening })
        var received: [AccountUnlockSnapshot] = []
        transport.onUnlockSnapshot = { received.append($0) }
        await transport.pollOnce(deviceID: fixture.deviceID)
        return try XCTUnwrap(received.last)
    }

    /// Keys of a second device, which shares the account key and signs with its own.
    private func otherDevice(
        sharing secrets: NativeTransportMemorySecretStore, of deviceID: UUID
    ) throws -> AccountDeviceKeyMaterial {
        let own = try XCTUnwrap(
            AccountDeviceKeyStore(secretStore: secrets).load(deviceID: deviceID)
        )
        let stranger = try makeFixture(accessToken: "other")
        let other = try XCTUnwrap(
            AccountDeviceKeyStore(secretStore: stranger.secrets).load(deviceID: stranger.deviceID)
        )
        return AccountDeviceKeyMaterial(
            accountRootKey: own.accountRootKey,
            signingPrivateKey: other.signingPrivateKey,
            encryptionPrivateKey: other.encryptionPrivateKey
        )
    }

    private func seal(
        _ unlock: EarlyUnlock, by writer: UUID, keys: AccountDeviceKeyMaterial,
        epoch: Int = 1, recordID: UUID? = nil
    ) throws -> CurfewProtocols.EncryptedRecord {
        try AccountRecordCrypto().seal(
            XCTUnwrap(UnlockRecordCodec.payload(from: unlock, deviceID: writer)),
            namespace: .unlocks, recordID: recordID ?? unlock.id, version: 1, writerCounter: 1,
            writerDeviceID: writer, keyEpoch: epoch, updatedAt: Self.evening, keys: keys
        ).wireRecord()
    }

    private func peer(
        _ deviceID: UUID, keys: AccountDeviceKeyMaterial
    ) -> CurfewProtocols.AccountDeviceEnrollment {
        CurfewProtocols.AccountDeviceEnrollment(
            deviceID: deviceID.uuidString.lowercased(),
            encryptionPublicKeyJwk: generatedKey(keys.encryptionPublicKey),
            enrolledAt: "2026-08-10T14:00:00Z", keyEpoch: 1, protocolVersion: "0.0",
            signingPublicKeyJwk: generatedKey(keys.signingPublicKey)
        )
    }
}
