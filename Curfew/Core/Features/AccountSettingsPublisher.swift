import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let accountSettingsLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "account-settings-sync"
)

/// Seals local schedule edits into ordered `account_settings` records and
/// records accepted versions in the rollback ledger so polls never echo them back.
@MainActor
final class AccountSettingsPublisher {
    private let secretStore: any AccountSecretStoring
    private let keyStore: AccountDeviceKeyStore
    private let outboxURL: URL
    private let now: () -> Date
    private var deferredSchedule: (
        schedule: WeeklySchedule,
        enrollment: CurfewKit.AccountDeviceEnrollment
    )?

    var hasDeferredSchedule: Bool {
        deferredSchedule != nil
    }

    init(
        secretStore: any AccountSecretStoring,
        keyStore: AccountDeviceKeyStore,
        outboxURL: URL = SharedPaths.applicationSupport
            .appendingPathComponent("encrypted-record-outbox.json"),
        now: @escaping () -> Date = Date.init
    ) {
        self.secretStore = secretStore
        self.keyStore = keyStore
        self.outboxURL = outboxURL
        self.now = now
    }

    func enqueueBestEffort(
        schedule: WeeklySchedule,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) {
        do {
            _ = try enqueue(schedule: schedule, enrollment: enrollment)
        } catch {
            accountSettingsLogger.error(
                "Could not queue schedule sync: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Returns `true` when queued into the outbox, or `false` when deferred
    /// behind an already-pending schedule record for this writer.
    @discardableResult
    func enqueue(
        schedule: WeeklySchedule,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) throws -> Bool {
        guard let keys = try keyStore.load(deviceID: enrollment.deviceID),
              enrollment.keyEpoch > 0
        else { throw NativeAccountSyncError.missingCredentials }
        let ledger = AccountSettingsVersionLedger(secretStore: secretStore)
        let accepted = try ledger.acceptedVersion(for: enrollment.deviceID)
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        do {
            _ = try outbox.enqueueVersioned(
                recordID: enrollment.deviceID,
                reusePending: false
            ) { counter, outboxVersion in
                let version = max(outboxVersion, accepted + 1)
                let payload = try AccountSettingsSchedulePayload.payload(from: schedule)
                let record = try AccountRecordCrypto().seal(
                    payload,
                    namespace: .accountSettings,
                    recordID: enrollment.deviceID,
                    version: version,
                    writerCounter: counter,
                    writerDeviceID: enrollment.deviceID,
                    keyEpoch: enrollment.keyEpoch,
                    updatedAt: now(),
                    keys: keys
                )
                return try record.wireRecord().jsonData()
            }
            return true
        } catch EncryptedRecordOutbox.OutboxError.pendingRecord {
            deferredSchedule = (schedule, enrollment)
            return false
        }
    }

    /// Records acceptance in the rollback ledger and queues the newest deferred
    /// schedule if another edit arrived while this record was in flight.
    func didFlush(recordID _: UUID, encryptedRecord: Data) throws {
        guard let wire = try? JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self,
            from: encryptedRecord
        ), wire.namespace == .accountSettings else { return }
        let decoded = try AccountEncryptedRecord.fromWire(wire)
        try AccountSettingsVersionLedger(secretStore: secretStore).accept(decoded)
        guard let deferred = deferredSchedule else { return }
        deferredSchedule = nil
        _ = try enqueue(schedule: deferred.schedule, enrollment: deferred.enrollment)
    }

    func pendingSettingsCount(deviceID: UUID) throws -> Int {
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: deviceID)
        return try outbox.pending().count { entry in
            (try? JSONDecoder().decode(
                CurfewProtocols.EncryptedRecord.self, from: entry.encryptedRecord
            ))?.namespace == .accountSettings
        }
    }
}
