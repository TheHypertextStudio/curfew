@testable import Curfew
@testable import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

/// Reflections travel to the account, and entries from other devices come back.
@MainActor
final class CheckpointAccountSyncTests: XCTestCase {
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    func testReflectionSurvivesTheWireFormat() throws {
        let original = Reflection(timestamp: fixedNow, gate: .evening, answers: [
            answer("How did today go?", .rating(value: 4, scale: 5)),
            answer("Mood?", .mood(.good)),
            answer("Tomorrow?", .text("Ship it."))
        ])

        let restored = try XCTUnwrap(
            CheckpointSyncCodec.reflection(from: CheckpointSyncCodec.entryPayload(from: original))
        )

        XCTAssertEqual(restored, original)
    }

    func testPublisherQueuesEachReflectionOnceEvenAfterAcceptance() throws {
        let fixture = try makePublisher()
        let reflection = Reflection(timestamp: fixedNow, gate: .morning, answers: [
            answer("Today is for", .text("The release"))
        ])

        XCTAssertTrue(
            try fixture.publisher.enqueue([reflection], enrollment: fixture.enrollment)
        )
        XCTAssertFalse(
            try fixture.publisher.enqueue([reflection], enrollment: fixture.enrollment)
        )
        let entry = try XCTUnwrap(fixture.outbox.pending().first)
        try fixture.outbox.acknowledge(entry)
        XCTAssertFalse(
            try fixture.publisher.enqueue([reflection], enrollment: fixture.enrollment)
        )

        let wire = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self, from: entry.encryptedRecord
        )
        XCTAssertEqual(wire.namespace, .checkpointEntries)
        XCTAssertEqual(wire.version, 1)
    }

    func testLongHistoryLeavesOutboxRoomForScheduleRecords() throws {
        let fixture = try makePublisher()
        let history = (0 ..< 80).map { day in
            Reflection(
                timestamp: fixedNow.addingTimeInterval(Double(day) * 86400),
                gate: .evening,
                answers: [answer("Note", .text("Day \(day)"))]
            )
        }

        XCTAssertTrue(try fixture.publisher.enqueue(history, enrollment: fixture.enrollment))
        XCTAssertEqual(try fixture.outbox.pending().count, 50)

        for entry in try fixture.outbox.pending() {
            try fixture.outbox.acknowledge(entry)
        }
        XCTAssertTrue(try fixture.publisher.enqueue(history, enrollment: fixture.enrollment))
        XCTAssertEqual(try fixture.outbox.pending().count, 30)
    }

    func testSnapshotFillsBothSidesWithoutEchoing() throws {
        let harness = try makeHarness()
        let here = Reflection(timestamp: fixedNow, gate: .morning, answers: [
            answer("Today is for", .text("Local"))
        ])
        let shared = Reflection(timestamp: fixedNow, gate: .evening, answers: [
            answer("Note", .text("Already there"))
        ])
        let elsewhere = Reflection(timestamp: fixedNow, gate: .evening, answers: [
            answer("Note", .text("Other Mac"))
        ])
        harness.recorder.record(here)
        harness.recorder.record(shared)

        let snapshot = AccountCheckpointSnapshot(
            entries: [shared, elsewhere].map { CheckpointSyncCodec.entryPayload(from: $0) }
                + [phoneEntry()],
            recordIDs: [shared.id, elsewhere.id, phoneEntryID]
        )
        harness.transport.callbacks?.onCheckpointSnapshot(snapshot)
        harness.transport.callbacks?.onCheckpointSnapshot(snapshot)

        XCTAssertEqual(
            Set(harness.recorder.stored.map(\.id)), [here.id, shared.id, elsewhere.id]
        )
        XCTAssertEqual(harness.recorder.stored.count, 3)
        XCTAssertEqual(harness.transport.published.map { $0.map(\.id) }, [[here.id], [here.id]])
        let synced = harness.model.reflectionState.syncedCheckpoints.entries
        XCTAssertEqual(synced.map(\.checkpointName), ["Afternoon check"])
        XCTAssertEqual(synced.first?.answers.map(\.text), ["3 of 5", "Yes"])
    }

    func testNamingTheOneThingPublishesItAtOnce() throws {
        let harness = try makeHarness()

        XCTAssertTrue(harness.model.saveTodaysOneThing("Finish Curfew"))

        XCTAssertEqual(harness.transport.published.count, 1)
        XCTAssertEqual(harness.transport.published.first?.first?.gate, .morning)
    }

    func testSyncedEntriesPersistPrivatelyAndExpire() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-checkpoints-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("synced.json")
        let entry = try XCTUnwrap(SyncedCheckpointEntry(phoneEntry()))

        SyncedCheckpointStore(url: url).merge([entry], keepingSince: .distantPast)

        let reopened = SyncedCheckpointStore(url: url)
        XCTAssertEqual(reopened.entries, [entry])
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]
        XCTAssertEqual(mode as? Int, 0o600)
        reopened.merge([], keepingSince: entry.askedAt.addingTimeInterval(1))
        XCTAssertTrue(SyncedCheckpointStore(url: url).entries.isEmpty)
    }

    // MARK: - Fixtures

    private let phoneEntryID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!

    private func phoneEntry() -> CheckpointEntryV1 {
        CheckpointEntryV1(
            answers: [
                CheckpointAnswerV1(
                    kind: .rating, prompt: "Energy?", questionID: UUID().uuidString,
                    scaleMax: 5, value: .integer(3)
                ),
                CheckpointAnswerV1(
                    kind: .yesNo, prompt: "Took a break?", questionID: UUID().uuidString,
                    scaleMax: nil, value: .bool(true)
                )
            ],
            askedAt: "2027-01-15T08:00:00.250Z", askedOn: "2027-01-15",
            checkpointID: UUID().uuidString.lowercased(), checkpointName: "Afternoon check",
            id: phoneEntryID.uuidString.lowercased(), resolvedAt: "2027-01-15T08:01:00Z",
            schemaVersion: 1, status: .answered
        )
    }

    private func answer(_ prompt: String, _ value: ReflectionValue) -> ReflectionAnswer {
        ReflectionAnswer(promptID: UUID(), promptTextSnapshot: prompt, value: value)
    }

    private struct PublisherFixture {
        let publisher: CheckpointSyncPublisher
        let outbox: EncryptedRecordOutbox
        let enrollment: CurfewKit.AccountDeviceEnrollment
    }

    private func makePublisher() throws -> PublisherFixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-checkpoint-pub-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("outbox.json")
        let keyStore = AccountDeviceKeyStore(secretStore: NativeTransportMemorySecretStore())
        let deviceID = UUID()
        _ = try keyStore.createEnrollment(deviceID: deviceID, keyEpoch: 1, createdAt: fixedNow)
        return PublisherFixture(
            publisher: CheckpointSyncPublisher(
                keyStore: keyStore, outboxURL: url, now: { self.fixedNow }
            ),
            outbox: EncryptedRecordOutbox(url: url, writerDeviceID: deviceID),
            enrollment: .init(deviceID: deviceID, keyEpoch: 1, enrolledAt: fixedNow)
        )
    }

    private struct Harness {
        let model: CurfewAppModel
        let recorder: InMemoryReflectionRecording
        let transport: CheckpointRecordingTransport
    }

    private func makeHarness() throws -> Harness {
        let suite = "Curfew.Checkpoints.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = CurfewSettingsStore(defaults: defaults)
        let enrollment = CurfewKit.AccountDeviceEnrollment(
            deviceID: UUID(), keyEpoch: 1, enrolledAt: fixedNow
        )
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        settings.accountSync = AccountSyncConfiguration(enrollment: enrollment, releasePolicy: nil)
        store.save(settings)
        let transport = CheckpointRecordingTransport()
        let engine = AccountSyncEngine(transport: transport)
        let recorder = InMemoryReflectionRecording()
        let model = CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            activityRecorder: NullActivityRecording(),
            reflectionState: ReflectionRuntimeState(recorder: recorder),
            accountSyncEngine: engine,
            lockoutDeadlineStore: .ephemeralForTesting(),
            enforcementClock: { self.fixedNow }
        )
        engine.start(enrollment: enrollment)
        return Harness(model: model, recorder: recorder, transport: transport)
    }
}

@MainActor
private final class CheckpointRecordingTransport: AccountSyncTransporting {
    private(set) var callbacks: AccountSyncTransportCallbacks?
    private(set) var published: [[Reflection]] = []

    func connect(deviceID _: UUID, callbacks: AccountSyncTransportCallbacks) {
        self.callbacks = callbacks
    }

    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}
    func publishReflections(
        _ reflections: [Reflection], enrollment _: CurfewKit.AccountDeviceEnrollment
    ) {
        published.append(reflections)
    }

    func disconnect() {}
}
