import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let morningReleaseLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "morning-release"
)

/// The person opened one of their devices for the morning. Every device on the
/// account shares these, so one unlock opens all of them.
struct MorningRelease: Equatable {
    /// How the person got through on the device they used.
    enum Kind: Equatable {
        /// They answered, or met the wake condition.
        case satisfied
        /// They left without answering.
        case override
    }

    let releasedAt: Date
    let kind: Kind
}

/// Writes and reads morning releases as `WakeOutcome` values in the encrypted
/// `campaigns` namespace, the form Curfew for Android already sends.
enum MorningReleaseCodec {
    static func payload(
        from release: MorningRelease, recordID: UUID, deviceID: UUID
    ) -> WakeOutcome {
        WakeOutcome(
            attemptsCompleted: nil,
            // The Mac has no alarm campaign, and readers match on time.
            campaignID: recordID.uuidString.lowercased(),
            releasedAt: ISO8601DateFormatter.curfew.string(from: release.releasedAt),
            result: release.kind == .satisfied ? .satisfied : .remoteOverride,
            satisfyingDeviceID: deviceID.uuidString.lowercased()
        )
    }

    static func release(from plaintext: Data) -> MorningRelease? {
        guard let outcome = try? WakeOutcome(data: plaintext),
              let releasedAt = CheckpointSyncCodec.parseInstant(outcome.releasedAt)
        else { return nil }
        return MorningRelease(
            releasedAt: releasedAt,
            kind: outcome.result == .satisfied ? .satisfied : .override
        )
    }

    /// Only a record an enrolled device signed, and that opens with the account
    /// key, counts. The coordinator can pass a release on but never make one.
    static func release(
        from record: CurfewProtocols.EncryptedRecord,
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data
    ) -> MorningRelease? {
        guard record.namespace == .campaigns,
              let writer = peers.first(where: {
                  $0.deviceID == record.writerDeviceID && $0.keyEpoch == record.keyEpoch
              }),
              let decoded = try? AccountEncryptedRecord.fromWire(record),
              let plaintext = try? AccountRecordCrypto().openPlaintext(
                  decoded,
                  accountRootKey: accountRootKey,
                  signingPublicKey: AccountPublicKeyJWK(
                      xCoordinate: writer.signingPublicKeyJwk.x,
                      yCoordinate: writer.signingPublicKeyJwk.y
                  )
              )
        else { return nil }
        return release(from: plaintext)
    }
}

/// Seals this Mac's morning releases into the ordered encrypted-record outbox,
/// so one made offline is sent when the connection returns.
@MainActor
final class MorningReleasePublisher {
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

    /// Returns the sealed record, which also goes to devices on the same network.
    @discardableResult
    func enqueue(
        _ release: MorningRelease,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) throws -> Data {
        guard let keys = try keyStore.load(deviceID: enrollment.deviceID),
              enrollment.keyEpoch > 0
        else { throw NativeAccountSyncError.missingCredentials }
        let recordID = UUID()
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        let entry = try outbox.enqueueVersioned(
            recordID: recordID, newRecordOnly: true
        ) { counter, version in
            try AccountRecordCrypto().seal(
                MorningReleaseCodec.payload(
                    from: release, recordID: recordID, deviceID: enrollment.deviceID
                ),
                namespace: .campaigns,
                recordID: recordID,
                version: version,
                writerCounter: counter,
                writerDeviceID: enrollment.deviceID,
                keyEpoch: enrollment.keyEpoch,
                // Readers skip old records by this time before opening them.
                updatedAt: release.releasedAt,
                keys: keys
            ).wireRecord().jsonData()
        }
        return entry.encryptedRecord
    }
}

@MainActor
extension NativeAccountSyncTransport {
    /// Reports what the person's other devices released, after every account read.
    func reportMorningReleases(
        in records: [CurfewProtocols.EncryptedRecord],
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        deviceID: UUID,
        accountRootKey: Data
    ) {
        let own = deviceID.uuidString.lowercased()
        // Records are kept for good, so open only the ones that could still matter.
        let cutoff = now().addingTimeInterval(-86400)
        let releases = records.filter {
            $0.namespace == .campaigns && $0.writerDeviceID != own
                && CheckpointSyncCodec.parseInstant($0.updatedAt).map { $0 > cutoff } == true
        }.compactMap {
            MorningReleaseCodec.release(from: $0, peers: peers, accountRootKey: accountRootKey)
        }
        guard !releases.isEmpty else { return }
        onMorningReleases?(releases)
    }

    /// Sends the release at once instead of on the next outbox check, because
    /// the person's other devices are waiting for it.
    func publishMorningRelease(
        _ release: MorningRelease,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) {
        do {
            let record = try morningReleasePublisher.enqueue(release, enrollment: enrollment)
            nearby?.link.offer(record, releasedAt: release.releasedAt)
        } catch {
            morningReleaseLogger.error(
                "Could not queue the morning release: \(String(describing: error), privacy: .public)"
            )
            return
        }
        reconciliation.expedite(.results, at: elapsed)
        launchDueReconciliations(deviceID: enrollment.deviceID, generation: connectionGeneration)
    }

    func receiveHint(_ message: String, deviceID: UUID, generation: Int) {
        guard isCurrentConnection(generation) else { return }
        reconciliation.invalidate(at: elapsed)
        if AccountSyncHint(message: message).namespace == AccountEncryptedRecordNamespace
            .campaigns.rawValue {
            reconciliation.expedite(.settings, at: elapsed)
        }
        launchDueReconciliations(deviceID: deviceID, generation: generation)
    }
}
