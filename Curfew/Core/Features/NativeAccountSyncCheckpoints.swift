import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let checkpointSyncLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "checkpoint-sync"
)

/// One read of the account's checkpoint entries.
struct AccountCheckpointSnapshot {
    /// Entries that verified against an enrolled device and decrypted.
    let entries: [CheckpointEntryV1]
    /// Every entry the account holds, including ones this Mac could not open.
    let recordIDs: Set<UUID>
}

@MainActor
extension NativeAccountSyncTransport {
    func enrolledDevices(
        deviceID: UUID, generation: Int
    ) async throws -> [CurfewProtocols.AccountDeviceEnrollment] {
        let credentials = try currentCredentials(deviceID: deviceID)
        guard let data = try await authorizedHTTP.get(
            path: "/sync/devices",
            deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), isCurrentConnection(generation) else { throw NativeAccountSyncError.invalidResponse }
        let devices = try JSONDecoder().decode(
            [CurfewProtocols.AccountDeviceEnrollment].self,
            from: data
        )
        nearby?.savedDevices.save(devices, deviceID: deviceID, at: now())
        return devices
    }

    /// Reports what the account holds after every read, even when it holds nothing,
    /// because that is when this Mac learns which reflections are still missing there.
    func reportCheckpointEntries(
        in allRecords: [CurfewProtocols.EncryptedRecord],
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data
    ) {
        let records = allRecords.filter { $0.namespace == .checkpointEntries }
        onCheckpointSnapshot?(AccountCheckpointSnapshot(
            entries: records.compactMap {
                checkpointEntry(from: $0, peers: peers, accountRootKey: accountRootKey)
            },
            recordIDs: Set(records.compactMap { UUID(uuidString: $0.recordID) })
        ))
    }

    /// What `record` says, or `nil` unless an enrolled device signed it at its
    /// current key epoch and it opens with the account key.
    func verifiedPlaintext(
        of record: CurfewProtocols.EncryptedRecord,
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data
    ) -> Data? {
        guard let writer = peers.first(where: {
            $0.deviceID == record.writerDeviceID && $0.keyEpoch == record.keyEpoch
        }), let decoded = try? AccountEncryptedRecord.fromWire(record) else { return nil }
        return try? AccountRecordCrypto().openPlaintext(
            decoded,
            accountRootKey: accountRootKey,
            signingPublicKey: AccountPublicKeyJWK(
                xCoordinate: writer.signingPublicKeyJwk.x,
                yCoordinate: writer.signingPublicKeyJwk.y
            )
        )
    }

    private func checkpointEntry(
        from record: CurfewProtocols.EncryptedRecord,
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data
    ) -> CheckpointEntryV1? {
        guard let plaintext = verifiedPlaintext(
                  of: record, peers: peers, accountRootKey: accountRootKey
              ),
              let entry = try? CheckpointSyncCodec.decodeEntry(plaintext),
              entry.id.caseInsensitiveCompare(record.recordID) == .orderedSame
        else { return nil }
        return entry
    }

    func publishReflections(
        _ reflections: [Reflection],
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) {
        do {
            guard try checkpointPublisher.enqueue(
                reflections.filter { !refusedHistory.contains($0.id) }, enrollment: enrollment
            ) else { return }
        } catch {
            // The next account read finds the same reflections missing and tries again.
            checkpointSyncLogger.error(
                "Could not queue reflections: \(String(describing: error), privacy: .public)"
            )
        }
        reconciliation.invalidate(at: elapsed)
        launchDueReconciliations(deviceID: enrollment.deviceID, generation: connectionGeneration)
    }
}
