import CurfewKit
import CurfewProtocolBridge
import CurfewProtocols
import Foundation

/// Queues results only for occurrences that name this enrolled verifier.
@MainActor
final class CommitmentResultPublisher {
    private let service: CommitmentTimeGoalService
    private let occurrences: CommitmentOccurrenceStore
    private let keyStore: AccountDeviceKeyStore
    private let outboxURL: URL
    private let now: () -> Date

    init(
        service: CommitmentTimeGoalService,
        occurrences: CommitmentOccurrenceStore = CommitmentOccurrenceStore(),
        keyStore: AccountDeviceKeyStore = AccountDeviceKeyStore(),
        outboxURL: URL = SharedPaths.applicationSupport
            .appendingPathComponent("encrypted-record-outbox.json"),
        now: @escaping () -> Date = Date.init
    ) {
        self.service = service
        self.occurrences = occurrences
        self.keyStore = keyStore
        self.outboxURL = outboxURL
        self.now = now
    }

    func enqueue(
        occurrenceID: UUID, enrollment: CurfewKit.AccountDeviceEnrollment,
        isCurrent: () -> Bool = { true }
    ) async throws {
        guard let keys = try keyStore.load(deviceID: enrollment.deviceID), enrollment.keyEpoch > 0
        else { throw NativeAccountSyncError.missingCredentials }
        let prepared = try await service.prepareResult(
            occurrenceID: occurrenceID, writerDeviceID: enrollment.deviceID,
            occurrences: occurrences
        )
        try Task.checkCancellation()
        guard isCurrent() else { throw CancellationError() }
        let recordID = prepared.conditionID
        let outbox = EncryptedRecordOutbox(url: outboxURL, writerDeviceID: enrollment.deviceID)
        _ = try service.enqueueResult(
            prepared, writerDeviceID: enrollment.deviceID, occurrences: occurrences,
            outbox: outbox
        ) { result, counter, version in
            let signedAt = now()
            guard signedAt >= result.observedAt, signedAt < result.expiresAt else {
                throw CommitmentTimeGoalService.ServiceError.changed
            }
            let record = try AccountRecordCrypto().seal(
                ProtocolV2Bridge.commitmentConditionResult(result), namespace: .policy,
                recordID: recordID, version: version, writerCounter: counter,
                writerDeviceID: enrollment.deviceID, keyEpoch: enrollment.keyEpoch,
                updatedAt: signedAt, keys: keys
            )
            return try record.policyWireRecord().jsonData()
        }
    }
}
