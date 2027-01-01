@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

/// Hears only what a test hands it, and keeps what the Mac sends.
private final class ScriptedCarrier: NearbyUnlockCarrying {
    private(set) var sent: [Data] = []
    private(set) var isOpen = false
    var failure: NearbyUnlockSocket.SocketError?

    func open(onPacket _: @escaping @Sendable (Data) -> Void) {
        isOpen = true
    }

    func refresh() {}

    func send(_ packet: Data) throws {
        if let failure { throw failure }
        sent.append(packet)
    }

    func close() {
        isOpen = false
    }
}

/// Morning unlocks heard over the local network, with and without the account service.
@MainActor
extension NativeAccountSyncTransportTests {
    private static let morning = Date(timeIntervalSince1970: 1_800_000_000)

    private enum Service {
        case answers, offline, refuses
    }

    // MARK: - Hearing another device

    func testNearbyUnlockCountsWithoutInternet() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone])
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [MorningRelease(releasedAt: Self.morning, kind: .satisfied)])
    }

    func testNearbyUnlockUsesTheServicesListWhenItAnswers() async throws {
        let mac = try NearbyMac(self, service: .answers)
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(
            mac.savedDevices.load(deviceID: mac.deviceID, at: Self.morning)?.count, 1,
            "The list is kept for a morning without internet"
        )
    }

    func testRemovedDeviceStopsCountingAtOnceWhileOnline() async throws {
        let mac = try NearbyMac(self, service: .answers, serviceLists: false)
        mac.saveDevices([mac.phone])
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [])
        XCTAssertEqual(mac.savedDevices.load(deviceID: mac.deviceID, at: Self.morning)?.count, 0)
    }

    func testRemovedDeviceStaysRemovedOffline() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([])
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [])
    }

    func testSavedListIsNotUsedWhenTheServiceRefusesThisMac() async throws {
        let mac = try NearbyMac(self, service: .refuses)
        mac.saveDevices([mac.phone])
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [])
    }

    func testOldSavedListIsNotUsed() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone], age: SavedAccountDevices.maximumAge + 60)
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [])
    }

    func testSavedListFromAnotherSignInIsNotUsed() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.savedDevices.save([mac.phone], deviceID: UUID(), at: Self.morning)
        let received = try await mac.hear(mac.unlock())
        XCTAssertEqual(received, [])
    }

    func testForgedNearbyUnlockIsIgnored() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone])
        let received = try await mac.hear(mac.unlock(signedBy: mac.ownKeys))
        XCTAssertEqual(received, [])
    }

    func testDamagedAndOwnRecordsAreIgnored() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone])
        let own = try mac.unlock(writer: mac.deviceID, signedBy: mac.ownKeys)
        let other = try mac.unlock(namespace: .checkpoints)
        for record in [Data("{}".utf8), own, other] {
            let received = await mac.hear(record)
            XCTAssertEqual(received, [])
        }
    }

    func testYesterdaysNearbyUnlockIsIgnored() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone])
        let received = try await mac.hear(
            mac.unlock(releasedAt: Self.morning.addingTimeInterval(-90000))
        )
        XCTAssertEqual(received, [])
    }

    func testNearbyUnlockIsIgnoredAfterSignOut() async throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.saveDevices([mac.phone])
        let record = try mac.unlock()
        let generation = mac.transport.connectionGeneration
        mac.transport.disconnect()
        var received: [MorningRelease] = []
        mac.transport.onMorningReleases = { received += $0 }
        await mac.transport.receiveNearbyRecord(
            record, deviceID: mac.deviceID, generation: generation
        )
        XCTAssertEqual(received, [])
    }

    // MARK: - Using the network

    func testTheAppHostingTestsNeverUsesTheLocalNetwork() {
        XCTAssertNil(NearbyUnlockSync.forThisProcess())
    }

    func testFirstUseWaitsUntilThePersonCanAnswerMacOS() throws {
        let mac = try NearbyMac(self, service: .offline)
        XCTAssertFalse(mac.update(mayAskForAccess: false))
        XCTAssertFalse(mac.nearby.link.isRunning)
        XCTAssertTrue(mac.carrier.sent.isEmpty)

        XCTAssertFalse(mac.update(mayAskForAccess: true))
        XCTAssertTrue(mac.nearby.link.isRunning)
        XCTAssertEqual(mac.carrier.sent.count, 1, "The first packet makes macOS ask")
    }

    func testLaterUsesStartBehindTheLock() throws {
        let mac = try NearbyMac(self, service: .offline)
        _ = mac.update(mayAskForAccess: true)
        mac.transport.disconnect()
        XCTAssertFalse(mac.nearby.link.isRunning)

        _ = mac.update(mayAskForAccess: false)
        XCTAssertTrue(mac.nearby.link.isRunning)
    }

    func testBlockedNetworkIsReported() throws {
        let mac = try NearbyMac(self, service: .offline)
        mac.carrier.failure = NearbyUnlockSocket.SocketError(code: EHOSTUNREACH)
        XCTAssertTrue(mac.update(mayAskForAccess: true))
    }

    func testAMacWithoutAccountKeysStaysQuiet() throws {
        let mac = try NearbyMac(self, service: .offline)
        XCTAssertFalse(mac.transport.updateNearbyUnlock(
            NearbyUnlockSchedule(morningStartedAt: nil, isMorningScreenUp: false),
            mayAskForAccess: true, deviceID: UUID()
        ))
        XCTAssertFalse(mac.nearby.link.isRunning)
    }

    // MARK: - Fixture

    /// This Mac, and a phone on the same account and network.
    @MainActor
    private struct NearbyMac {
        let deviceID: UUID
        let phoneID = UUID()
        let ownKeys: AccountDeviceKeyMaterial
        let phoneKeys: AccountDeviceKeyMaterial
        let phone: CurfewProtocols.AccountDeviceEnrollment
        let carrier = ScriptedCarrier()
        let savedDevices: SavedAccountDevices
        let nearby: NearbyUnlockSync
        let transport: NativeAccountSyncTransport

        init(
            _ test: NativeAccountSyncTransportTests, service: Service, serviceLists: Bool = true
        ) throws {
            let fixture = try test.makeFixture(accessToken: "resource-bound-access-token")
            let stranger = try test.makeFixture(accessToken: "other")
            self.deviceID = fixture.deviceID
            self.ownKeys = try XCTUnwrap(
                AccountDeviceKeyStore(secretStore: fixture.secrets).load(deviceID: fixture.deviceID)
            )
            let other = try XCTUnwrap(
                AccountDeviceKeyStore(secretStore: stranger.secrets)
                    .load(deviceID: stranger.deviceID)
            )
            self.phoneKeys = AccountDeviceKeyMaterial(
                accountRootKey: ownKeys.accountRootKey,
                signingPrivateKey: other.signingPrivateKey,
                encryptionPrivateKey: other.encryptionPrivateKey
            )
            self.phone = test.enrolled(phoneID, keys: phoneKeys)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("nearby-unlock-\(UUID()).json")
            let suite = "NearbyUnlockSyncTests.\(UUID())"
            test.addTeardownBlock {
                try? FileManager.default.removeItem(at: url)
                UserDefaults().removePersistentDomain(forName: suite)
            }
            self.savedDevices = SavedAccountDevices(url: url)
            let morning = NativeAccountSyncTransportTests.morning
            self.nearby = try NearbyUnlockSync(
                link: NearbyUnlockLink(carrier: carrier, now: { morning }),
                savedDevices: savedDevices,
                defaults: XCTUnwrap(UserDefaults(suiteName: suite))
            )
            let listed = try JSONEncoder().encode(serviceLists ? [phone] : [])
            NativeTransportURLProtocol.handler = { request in
                guard service != .offline else { throw URLError(.notConnectedToInternet) }
                guard service != .refuses else { return (403, Data("{}".utf8)) }
                guard request.url?.path == "/sync/devices" else {
                    return try NativeAccountSyncTransportTests.pollingResponse(for: request)
                }
                return (200, listed)
            }
            defer { NativeTransportURLProtocol.handler = nil }
            self.transport = test.makeTransport(
                secrets: fixture.secrets, nearby: nearby, now: { morning.addingTimeInterval(1) }
            )
        }

        func saveDevices(
            _ devices: [CurfewProtocols.AccountDeviceEnrollment], age: TimeInterval = 0
        ) {
            savedDevices.save(
                devices, deviceID: deviceID,
                at: NativeAccountSyncTransportTests.morning.addingTimeInterval(-age)
            )
        }

        func unlock(
            writer: UUID? = nil, signedBy keys: AccountDeviceKeyMaterial? = nil,
            namespace: AccountEncryptedRecordNamespace = .campaigns,
            releasedAt: Date? = nil
        ) throws -> Data {
            let releasedAt = releasedAt ?? NativeAccountSyncTransportTests.morning
            let recordID = UUID()
            return try AccountRecordCrypto().seal(
                MorningReleaseCodec.payload(
                    from: MorningRelease(releasedAt: releasedAt, kind: .satisfied),
                    recordID: recordID, deviceID: writer ?? phoneID
                ),
                namespace: namespace, recordID: recordID, version: 1, writerCounter: 1,
                writerDeviceID: writer ?? phoneID, keyEpoch: 1, updatedAt: releasedAt,
                keys: keys ?? phoneKeys
            ).wireRecord().jsonData()
        }

        func hear(_ record: Data) async -> [MorningRelease] {
            var received: [MorningRelease] = []
            transport.onMorningReleases = { received += $0 }
            await transport.receiveNearbyRecord(
                record, deviceID: deviceID, generation: transport.connectionGeneration
            )
            return received
        }

        func update(mayAskForAccess: Bool) -> Bool {
            transport.updateNearbyUnlock(
                NearbyUnlockSchedule(morningStartedAt: nil, isMorningScreenUp: false),
                mayAskForAccess: mayAskForAccess, deviceID: deviceID
            )
        }
    }
}
