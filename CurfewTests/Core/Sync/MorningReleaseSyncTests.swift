@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

/// The morning unlock as the account carries it: encrypted, signed by the
/// device that was unlocked, and read by every other one.
@MainActor
extension NativeAccountSyncTransportTests {
    private static let morning = Date(timeIntervalSince1970: 1_800_000_000)

    func testAnotherDevicesMorningUnlockIsReported() async throws {
        let received = try await morningReleases(writer: UUID())
        XCTAssertEqual(received, [MorningRelease(releasedAt: Self.morning, kind: .satisfied)])
    }

    func testThisMacsOwnUnlockIsNotReportedBack() async throws {
        let received = try await morningReleases(writer: nil)
        XCTAssertEqual(received, [])
    }

    func testAnUnlockFromADeviceThatIsNotEnrolledIsIgnored() async throws {
        let received = try await morningReleases(writer: UUID(), isEnrolled: false)
        XCTAssertEqual(received, [])
    }

    func testAnUnlockSignedByTheWrongDeviceIsIgnored() async throws {
        let received = try await morningReleases(writer: UUID(), signsWithOwnKey: false)
        XCTAssertEqual(received, [])
    }

    func testPublishedUnlockOpensWithTheAccountKeyAndReadsBack() throws {
        let fixture = try makeFixture(accessToken: "resource-bound-access-token")
        let keyStore = AccountDeviceKeyStore(secretStore: fixture.secrets)
        let keys = try XCTUnwrap(keyStore.load(deviceID: fixture.deviceID))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("morning-release-\(UUID()).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let release = MorningRelease(releasedAt: Self.morning, kind: .override)

        try MorningReleasePublisher(keyStore: keyStore, outboxURL: url).enqueue(
            release,
            enrollment: CurfewKit.AccountDeviceEnrollment(
                deviceID: fixture.deviceID, keyEpoch: 1, enrolledAt: Self.morning
            )
        )

        let entries = try EncryptedRecordOutbox(
            url: url, writerDeviceID: fixture.deviceID
        ).pending()
        XCTAssertEqual(entries.count, 1)
        let record = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self, from: XCTUnwrap(entries.first).encryptedRecord
        )
        XCTAssertEqual(record.namespace, .campaigns)
        XCTAssertEqual(
            MorningReleaseCodec.release(
                from: record, peers: [enrolled(fixture.deviceID, keys: keys)],
                accountRootKey: keys.accountRootKey
            ),
            release
        )
    }

    /// Reads one account holding a single unlock. No `writer` means this Mac.
    private func morningReleases(
        writer: UUID?, isEnrolled: Bool = true, signsWithOwnKey: Bool = true
    ) async throws -> [MorningRelease] {
        let fixture = try makeFixture(accessToken: "resource-bound-access-token")
        let own = try XCTUnwrap(
            AccountDeviceKeyStore(secretStore: fixture.secrets).load(deviceID: fixture.deviceID)
        )
        // Another device shares the account key and signs with its own.
        let stranger = try makeFixture(accessToken: "other")
        let other = try XCTUnwrap(
            AccountDeviceKeyStore(secretStore: stranger.secrets).load(deviceID: stranger.deviceID)
        )
        let writerKeys = AccountDeviceKeyMaterial(
            accountRootKey: own.accountRootKey,
            signingPrivateKey: other.signingPrivateKey,
            encryptionPrivateKey: other.encryptionPrivateKey
        )
        let writerID = writer ?? fixture.deviceID
        let signingKeys = writer != nil && signsWithOwnKey ? writerKeys : own
        let recordID = UUID()
        let record = try AccountRecordCrypto().seal(
            MorningReleaseCodec.payload(
                from: MorningRelease(releasedAt: Self.morning, kind: .satisfied),
                recordID: recordID, deviceID: writerID
            ),
            namespace: .campaigns, recordID: recordID, version: 1, writerCounter: 1,
            writerDeviceID: writerID, keyEpoch: 1, updatedAt: Self.morning, keys: signingKeys
        )
        var peers = [enrolled(fixture.deviceID, keys: own)]
        if let writer, isEnrolled {
            peers.append(enrolled(writer, keys: writerKeys))
        }
        let recordData = try JSONEncoder().encode([record])
        let peerData = try JSONEncoder().encode(peers)
        NativeTransportURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("GET", "/sync/records"): return (200, recordData)
            case ("GET", "/sync/devices"): return (200, peerData)
            // This Mac offers every other enrolled device the account key.
            case ("PUT", let path?) where path.hasSuffix("/root-key-envelope"):
                return (204, Data())
            default: return try Self.pollingResponse(for: request)
            }
        }
        defer { NativeTransportURLProtocol.handler = nil }
        let transport = makeTransport(
            secrets: fixture.secrets, now: { Self.morning.addingTimeInterval(1) }
        )
        var received: [MorningRelease] = []
        transport.onMorningReleases = { received += $0 }
        await transport.pollOnce(deviceID: fixture.deviceID)
        return received
    }

    private func enrolled(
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
