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

/// Seals early unlocks into the ordered encrypted-record outbox.
@MainActor
final class UnlockSyncPublisher {
    private static let maximumQueued = 50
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
        // Leaves outbox room for schedule and morning records during a long first copy.
        var room = try Self.maximumQueued - outbox.pending().count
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
        guard !serviceRefusesUnlocks else { return }
        do {
            guard try unlockPublisher.enqueue(unlocks, enrollment: enrollment) else { return }
        } catch {
            // The next account read finds the same unlocks missing and tries again.
            unlockSyncLogger.error(
                "Could not queue early unlocks: \(String(describing: error), privacy: .public)"
            )
        }
        reconciliation.invalidate(at: elapsed)
        launchDueReconciliations(deviceID: enrollment.deviceID, generation: connectionGeneration)
    }

    /// A service that does not know this kind of record refuses it every time.
    /// Letting it go keeps the schedule and morning records behind it moving,
    /// and the unlock is offered again after the next connection.
    func setAsideRefusedUnlock(
        _ entry: EncryptedRecordOutbox.Entry, in outbox: EncryptedRecordOutbox
    ) throws {
        serviceRefusesUnlocks = true
        try outbox.forgetVersion(of: entry.recordID)
        unlockSyncLogger.error("Curfew Sync did not accept an early unlock.")
    }
}
