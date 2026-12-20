import CryptoKit
@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

@MainActor
final class AccountSettingsPublishTests: XCTestCase {
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    func testSchedulePayloadRoundTripsEveryModeAndEdge() throws {
        let schedule = WeeklySchedule(rules: [
            .monday: DayRule(isDayOff: false, lockMinutes: 1320, unlockMinutes: 360, mode: .time),
            .tuesday: DayRule(
                isDayOff: false, lockMinutes: 1320, unlockMinutes: 360,
                mode: .hours, hoursLimitMinutes: 480
            ),
            .wednesday: DayRule(
                isDayOff: false, lockMinutes: 0, unlockMinutes: 420,
                mode: .combined, hoursLimitMinutes: 600, exception: DayRuleException()
            ),
            .thursday: DayRule(isDayOff: false, lockMinutes: 1470, unlockMinutes: 450, mode: .time),
            .friday: DayRule(isDayOff: false, lockMinutes: 1380, unlockMinutes: 480, mode: .time),
            .saturday: DayRule(isDayOff: true, lockMinutes: 1380, unlockMinutes: 540, mode: .time),
            .sunday: DayRule(isDayOff: true, lockMinutes: 1320, unlockMinutes: 480, mode: .time)
        ])
        let decoded = try AccountSettingsSchedulePayload.schedule(
            from: AccountSettingsSchedulePayload.encode(schedule)
        )
        XCTAssertEqual(decoded.rule(for: .monday), schedule.rule(for: .monday))
        XCTAssertEqual(decoded.rule(for: .tuesday), schedule.rule(for: .tuesday))
        XCTAssertEqual(decoded.rule(for: .wednesday), schedule.rule(for: .wednesday))
        XCTAssertEqual(decoded.rule(for: .thursday).lockMinutes, 30)
        XCTAssertEqual(decoded.rule(for: .thursday).unlockMinutes, 450)
        XCTAssertEqual(decoded.rule(for: .friday), schedule.rule(for: .friday))
        XCTAssertEqual(decoded.rule(for: .saturday), schedule.rule(for: .saturday))
        XCTAssertEqual(decoded.rule(for: .sunday), schedule.rule(for: .sunday))
    }

    func testSchedulePayloadRejectsOutOfRangeHoursLimit() {
        let schedule = WeeklySchedule(rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
            ($0, DayRule(
                isDayOff: false,
                lockMinutes: 1320,
                unlockMinutes: 360,
                mode: .hours,
                hoursLimitMinutes: 1441
            ))
        }))
        XCTAssertThrowsError(try AccountSettingsSchedulePayload.encode(schedule))
    }

    func testAccountSettingsWireRecordRoundTripsAndDecrypts() throws {
        let keys = makeTestKeys()
        let deviceID = UUID()
        let schedule = sampleSchedule(lockMinutes: 1320)
        let sealed = try AccountRecordCrypto().seal(
            AccountSettingsSchedulePayload.payload(from: schedule),
            namespace: .accountSettings, recordID: UUID(),
            version: 1, writerCounter: 1, writerDeviceID: deviceID,
            keyEpoch: 1, updatedAt: fixedNow, keys: keys
        )
        let wire = try sealed.wireRecord()
        XCTAssertEqual(wire.namespace, .accountSettings)
        XCTAssertEqual(try decryptSchedule(wire, keys: keys), schedule)
    }

    func testPublisherEnqueuesMonotonicallyRespectsLedgerAndDefersWhilePending() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-settings-pub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let outboxURL = dir.appendingPathComponent("encrypted-record-outbox.json")
        let secrets = PublishMemorySecretStore()
        let keyStore = AccountDeviceKeyStore(secretStore: secrets)
        let deviceID = UUID()
        _ = try keyStore.createEnrollment(deviceID: deviceID, keyEpoch: 1, createdAt: fixedNow)
        let keys = try XCTUnwrap(keyStore.load(deviceID: deviceID))
        let enrollment = CurfewKit.AccountDeviceEnrollment(
            deviceID: deviceID, keyEpoch: 1, enrolledAt: fixedNow
        )
        let ledger = AccountSettingsVersionLedger(secretStore: secrets)
        try seedLedger(ledger, deviceID: deviceID, version: 4, keys: keys)
        var tick = fixedNow
        let publisher = AccountSettingsPublisher(
            secretStore: secrets, keyStore: keyStore, outboxURL: outboxURL, now: { tick }
        )
        let second = sampleSchedule(lockMinutes: 1290)
        XCTAssertTrue(try publisher.enqueue(
            schedule: sampleSchedule(lockMinutes: 1320), enrollment: enrollment
        ))
        XCTAssertFalse(try publisher.enqueue(schedule: second, enrollment: enrollment))
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: deviceID)
        let firstEntry = try XCTUnwrap(outbox.pending().first)
        XCTAssertEqual(try decodeWire(firstEntry).version, 5)
        try outbox.acknowledge(firstEntry)
        tick = fixedNow.addingTimeInterval(10)
        try publisher.didFlush(
            recordID: firstEntry.recordID, encryptedRecord: firstEntry.encryptedRecord
        )
        XCTAssertEqual(try ledger.acceptedVersion(for: deviceID), 5)
        let secondWire = try decodeWire(XCTUnwrap(outbox.pending().first))
        XCTAssertEqual(secondWire.version, 6)
        XCTAssertEqual(try decryptSchedule(secondWire, keys: keys), second)
    }

    func testEngineClearsPendingAfterPublishAndRead() {
        let transport = PublishRecordingTransport()
        let engine = AccountSyncEngine(transport: transport)
        let enrollment = CurfewKit.AccountDeviceEnrollment(
            deviceID: UUID(), keyEpoch: 1, enrolledAt: fixedNow
        )
        engine.start(enrollment: enrollment)
        transport.callbacks?.onSynchronized(fixedNow)
        transport.callbacks?.onEncryptedSettingsRead(fixedNow)
        XCTAssertEqual(engine.syncStatus, .synchronized(fixedNow))

        engine.publishLocalSchedule(sampleSchedule(lockMinutes: 1320), enrollment: enrollment)
        XCTAssertEqual(engine.syncStatus, .pendingEncryption)
        XCTAssertEqual(transport.publishedSchedules.count, 1)

        let ack = fixedNow.addingTimeInterval(5)
        transport.callbacks?.onEncryptedSettingsPublished(ack)
        XCTAssertEqual(engine.syncStatus, .synchronized(ack))
    }

    func testRemoteScheduleDoesNotEchoBackToTransport() throws {
        let suite = "Curfew.NoEcho.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        let enrollment = CurfewKit.AccountDeviceEnrollment(
            deviceID: UUID(), keyEpoch: 1, enrolledAt: fixedNow
        )
        settings.accountSync = AccountSyncConfiguration(enrollment: enrollment, releasePolicy: nil)
        settings.schedule = sampleSchedule(lockMinutes: 1320)
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)

        let transport = PublishRecordingTransport()
        let engine = AccountSyncEngine(transport: transport)
        let model = CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: NullActivityRecording(),
            accountSyncEngine: engine,
            lockoutDeadlineStore: .ephemeralForTesting(),
            enforcementClock: { self.fixedNow }
        )
        engine.start(enrollment: enrollment)

        let incoming = sampleSchedule(lockMinutes: 1260)
        engine.receiveAuthenticatedRemoteSchedule(incoming)

        XCTAssertEqual(model.settings.pendingScheduleChange?.proposedSchedule, incoming)
        XCTAssertTrue(transport.publishedSchedules.isEmpty)
    }

    private func seedLedger(
        _ ledger: AccountSettingsVersionLedger,
        deviceID: UUID, version: Int, keys: AccountDeviceKeyMaterial
    ) throws {
        let prior = try AccountRecordCrypto().seal(
            AccountSettingsSchedulePayload.payload(from: sampleSchedule(lockMinutes: 1300)),
            namespace: .accountSettings, recordID: deviceID, version: version,
            writerCounter: version, writerDeviceID: deviceID, keyEpoch: 1,
            updatedAt: fixedNow, keys: keys
        )
        try ledger.accept(prior)
    }

    private func decodeWire(
        _ entry: EncryptedRecordOutbox.Entry
    ) throws -> CurfewProtocols.EncryptedRecord {
        try JSONDecoder().decode(CurfewProtocols.EncryptedRecord.self, from: entry.encryptedRecord)
    }

    private func decryptSchedule(
        _ wire: CurfewProtocols.EncryptedRecord, keys: AccountDeviceKeyMaterial
    ) throws -> WeeklySchedule {
        try AccountSettingsSchedulePayload.schedule(
            from: AccountRecordCrypto().openPlaintext(
                AccountEncryptedRecord.fromWire(wire),
                accountRootKey: keys.accountRootKey,
                signingPublicKey: keys.signingPublicKey
            )
        )
    }

    private func makeTestKeys() -> AccountDeviceKeyMaterial {
        AccountDeviceKeyMaterial(
            accountRootKey: Data(repeating: 0x42, count: 32),
            signingPrivateKey: P256.Signing.PrivateKey().rawRepresentation,
            encryptionPrivateKey: P256.KeyAgreement.PrivateKey().rawRepresentation
        )
    }

    private func sampleSchedule(lockMinutes: Int) -> WeeklySchedule {
        WeeklySchedule(rules: Dictionary(uniqueKeysWithValues: Weekday.allCases.map {
            ($0, DayRule(isDayOff: false, lockMinutes: lockMinutes, unlockMinutes: 360))
        }))
    }
}

@MainActor
private final class PublishRecordingTransport: AccountSyncTransporting {
    private(set) var callbacks: AccountSyncTransportCallbacks?
    private(set) var publishedSchedules: [WeeklySchedule] = []

    func connect(deviceID _: UUID, callbacks: AccountSyncTransportCallbacks) {
        self.callbacks = callbacks
    }

    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}
    func publishLocalSchedule(
        _ schedule: WeeklySchedule,
        enrollment _: CurfewKit.AccountDeviceEnrollment
    ) {
        publishedSchedules.append(schedule)
    }

    func disconnect() {}
}

private final class PublishMemorySecretStore: AccountSecretStoring, @unchecked Sendable {
    private var values: [String: Data] = [:]

    func data(for key: String) throws -> Data? { values[key] }
    func save(_ data: Data, for key: String) throws { values[key] = data }
    func delete(_ key: String) throws { values.removeValue(forKey: key) }
}
