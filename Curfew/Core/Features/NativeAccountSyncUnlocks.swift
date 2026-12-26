import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let unlockSyncLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "unlock-sync"
)

/// One read of the account's early unlocks.
struct AccountUnlockSnapshot {
    /// Unlocks that verified against an enrolled device and decrypted.
    let unlocks: [EarlyUnlock]
    /// Every unlock the account holds, including ones this Mac could not open.
    let recordIDs: Set<UUID>
}

extension EncryptedRecordOutbox {
    /// How many records of one kind of history may wait at once. The service
    /// takes a Mac's records in the order they were sealed, so a morning release
    /// waits for everything queued before it. The rest of a long history is
    /// queued a few at a time, after each account read.
    private static let maximumQueuedHistory = 10

    func historyRoom(
        in namespace: CurfewProtocols.EncryptedRecordNamespace
    ) throws -> Int {
        let decoder = JSONDecoder()
        let queued = try pending().count { entry in
            let record = try decoder.decode(
                CurfewProtocols.EncryptedRecord.self, from: entry.encryptedRecord
            )
            return record.namespace == namespace
        }
        return Self.maximumQueuedHistory - queued
    }
}

/// Seals early unlocks into the ordered encrypted-record outbox.
@MainActor
final class UnlockSyncPublisher {
    private let keyStore: AccountDeviceKeyStore
    private let outboxURL: URL

    init(
        keyStore: AccountDeviceKeyStore,
        outboxURL: URL = SharedPaths.applicationSupport
            .appendingPathComponent("encrypted-record-outbox.json")
    ) {
        self.keyStore = keyStore
        self.outboxURL = outboxURL
    }

    /// Queues each unlock the outbox has never held. One outside the shared
    /// format, such as an old reason over the limit, stays on this Mac only.
    /// Returns whether it queued any.
    func enqueue(
        _ unlocks: [EarlyUnlock],
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) throws -> Bool {
        guard let keys = try keyStore.load(deviceID: enrollment.deviceID),
              enrollment.keyEpoch > 0
        else { throw NativeAccountSyncError.missingCredentials }
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        var room = try outbox.historyRoom(in: .unlocks)
        var queuedAny = false
        for unlock in unlocks where room > 0 {
            guard let payload = UnlockRecordCodec.payload(
                from: unlock, deviceID: enrollment.deviceID
            ), try !outbox.hasVersionedRecord(unlock.id) else { continue }
            _ = try outbox.enqueueVersioned(
                recordID: unlock.id, newRecordOnly: true
            ) { counter, version in
                try AccountRecordCrypto().seal(
                    payload,
                    namespace: .unlocks,
                    recordID: unlock.id,
                    version: version,
                    writerCounter: counter,
                    writerDeviceID: enrollment.deviceID,
                    keyEpoch: enrollment.keyEpoch,
                    updatedAt: unlock.startsAt,
                    keys: keys
                ).wireRecord().jsonData()
            }
            room -= 1
            queuedAny = true
        }
        return queuedAny
    }
}

@MainActor
extension NativeAccountSyncTransport {
    /// Reports the checkpoint entries and early unlocks the account holds,
    /// after every read and even when there are none.
    func reportHistory(
        in records: [CurfewProtocols.EncryptedRecord],
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data
    ) {
        reportCheckpointEntries(in: records, peers: peers, accountRootKey: accountRootKey)
        let unlocks = records.filter { $0.namespace == .unlocks }
        onUnlockSnapshot?(AccountUnlockSnapshot(
            unlocks: unlocks.compactMap { record in
                verifiedPlaintext(of: record, peers: peers, accountRootKey: accountRootKey)
                    .flatMap(UnlockRecordCodec.unlock(from:))
                    .flatMap { $0.id == UUID(uuidString: record.recordID) ? $0 : nil }
            },
            recordIDs: Set(unlocks.compactMap { UUID(uuidString: $0.recordID) })
        ))
    }

    func publishUnlocks(
        _ unlocks: [EarlyUnlock],
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) {
        do {
            guard try unlockPublisher.enqueue(
                unlocks.filter { !refusedHistory.contains($0.id) }, enrollment: enrollment
            ) else { return }
        } catch {
            // The next account read finds the same unlocks missing and tries again.
            unlockSyncLogger.error(
                "Could not queue early unlocks: \(String(describing: error), privacy: .public)"
            )
        }
        reconciliation.invalidate(at: elapsed)
        launchDueReconciliations(deviceID: enrollment.deviceID, generation: connectionGeneration)
    }

    /// The service refuses the same early unlock or reflection every time.
    /// Letting it go keeps the schedule and morning records behind it moving,
    /// and it is offered again after the next connection.
    func setAsideRefusedHistory(
        _ entry: EncryptedRecordOutbox.Entry, in outbox: EncryptedRecordOutbox
    ) throws {
        refusedHistory.insert(entry.recordID)
        try outbox.forgetVersion(of: entry.recordID)
        unlockSyncLogger.error("Curfew Sync did not accept an early unlock or a reflection.")
    }
}
