import CurfewKit
import CurfewProtocolBridge
import CurfewProtocols
import Foundation
import OSLog

private let commitmentSyncLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "commitment-verification"
)

/// Commitment verification and the ordered encrypted-record outbox, which
/// account sync drains on the results channel.
@MainActor
extension NativeAccountSyncTransport {
    static func healthChannel(
        _ channel: AccountSyncReconciliationSchedule
            .Channel
    ) -> AccountHealthChannel {
        switch channel {
        case .commands: .remoteCommands
        case .overrides: .remoteOverride
        case .wake: .accountState
        case .peers: .peerDevices
        case .results: .commandResults
        case .settings: .encryptedSettings
        case .commitments: .commitmentVerification
        }
    }

    func publishLocalSchedule(
        _ schedule: WeeklySchedule,
        enrollment: CurfewKit.AccountDeviceEnrollment
    ) {
        accountSettingsPublisher.enqueueBestEffort(schedule: schedule, enrollment: enrollment)
        reconciliation.invalidate(at: elapsed)
        launchDueReconciliations(deviceID: enrollment.deviceID, generation: connectionGeneration)
    }

    /// Publishes queued encrypted records before command results, and skips the
    /// network entirely when neither has anything waiting.
    func reconcileResults(deviceID: UUID, generation: Int) async throws {
        if try resultExchangeStore.pendingResults().isEmpty,
           try encryptedOutbox(deviceID: deviceID).pending().isEmpty {
            return
        }
        try await publishEncryptedRecords(deviceID: deviceID, generation: generation)
        try await reconcilePendingResults(deviceID: deviceID, generation: generation)
    }

    func refreshCommitmentResults(deviceID: UUID, generation: Int) async throws {
        let failures = try await commitmentScheduler.refresh(deviceID: deviceID, at: now()) { id in
            guard self.isCurrentConnection(generation) else { throw CancellationError() }
            guard let enrollment = try CurfewSettingsStore.production().loadChecked()
                .accountSync.enrollment, enrollment.deviceID == deviceID
            else { throw NativeAccountSyncError.invalidResponse }
            try await self.commitmentPublisher.enqueue(occurrenceID: id, enrollment: enrollment) {
                self.isCurrentConnection(generation)
            }
        }
        let failed = failures > 0
        if failed, !commitmentVerificationFailed {
            commitmentSyncLogger.error("Could not refresh one or more commitment observations.")
        } else if !failed, commitmentVerificationFailed {
            commitmentSyncLogger.info("Commitment observations recovered or are no longer active.")
        }
        commitmentVerificationFailed = failed
    }

    private func encryptedOutbox(deviceID: UUID) -> EncryptedRecordOutbox {
        EncryptedRecordOutbox(
            url: SharedPaths.applicationSupport
                .appendingPathComponent("encrypted-record-outbox.json"),
            writerDeviceID: deviceID
        )
    }

    private func publishEncryptedRecords(deviceID: UUID, generation: Int) async throws {
        let outbox = encryptedOutbox(deviceID: deviceID)
        guard try !outbox.pending().isEmpty else { return }
        if encryptedRecordSender?.deviceID != deviceID {
            encryptedRecordSender = (deviceID, EncryptedRecordOutboxSender(outbox: outbox))
        }
        guard let sender = encryptedRecordSender?.sender
        else { throw NativeAccountSyncError.invalidResponse }
        let credentials = try currentCredentials(deviceID: deviceID)
        var flushedSettings = false
        while try !outbox.pending().isEmpty {
            var acknowledgedSettings: [EncryptedRecordOutbox.Entry] = []
            try await sender.flush { entry in
                guard self.isCurrentConnection(generation) else { throw CancellationError() }
                let queued = try JSONDecoder().decode(
                    CurfewProtocols.EncryptedRecord.self,
                    from: entry.encryptedRecord
                )
                guard try ProtocolV2Bridge.matchesEncryptedRecord(
                    queued, queued: entry.encryptedRecord, recordID: entry.recordID,
                    counter: entry.counter, writerDeviceID: deviceID
                ) else { throw NativeAccountSyncError.invalidResponse }
                do {
                    try await self.postOrConfirmAccepted(
                        entry, deviceID: deviceID, generation: generation, credentials: credentials
                    )
                } catch NativeAccountSyncError.rejected(400)
                    where queued.namespace == .unlocks || queued.namespace == .checkpointEntries {
                    try self.setAsideRefusedHistory(entry, in: outbox)
                }
                if queued.namespace == .accountSettings {
                    acknowledgedSettings.append(entry)
                }
            }
            for entry in acknowledgedSettings {
                flushedSettings = true
                try accountSettingsPublisher.didFlush(
                    recordID: entry.recordID, encryptedRecord: entry.encryptedRecord
                )
            }
        }
        if flushedSettings, !accountSettingsPublisher.hasDeferredSchedule {
            onEncryptedSettingsPublished?(now())
        }
    }

    private func postOrConfirmAccepted(
        _ entry: EncryptedRecordOutbox.Entry,
        deviceID: UUID,
        generation: Int,
        credentials: (accessToken: String, keys: AccountDeviceKeyMaterial)
    ) async throws {
        do {
            let response = try await authorizedHTTP.post(
                path: "/sync/records", body: entry.encryptedRecord, deviceID: deviceID,
                accessToken: credentials.accessToken,
                signingPrivateKey: credentials.keys.signingPrivateKey
            )
            guard isCurrentConnection(generation),
                  try ProtocolV2Bridge.matchesEncryptedRecordAcceptance(
                      response, queued: entry.encryptedRecord, recordID: entry.recordID,
                      counter: entry.counter, writerDeviceID: deviceID
                  ) else { throw NativeAccountSyncError.invalidResponse }
        } catch NativeAccountSyncError.rejected(409) {
            guard try await alreadyAccepted(
                entry, deviceID: deviceID, generation: generation, credentials: credentials
            ) else { throw NativeAccountSyncError.invalidResponse }
        }
    }

    private func alreadyAccepted(
        _ entry: EncryptedRecordOutbox.Entry, deviceID: UUID, generation: Int,
        credentials: (accessToken: String, keys: AccountDeviceKeyMaterial)
    ) async throws -> Bool {
        guard let data = try await authorizedHTTP.get(
            path: "/sync/records", deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), data.count <= 16_777_216 else { throw NativeAccountSyncError.invalidResponse }
        let records = try JSONDecoder().decode([CurfewProtocols.EncryptedRecord].self, from: data)
        guard isCurrentConnection(generation) else { throw CancellationError() }
        return try records.contains {
            // An unlock is written once, so whoever wrote it, there is nothing left to send.
            if $0.namespace == .unlocks {
                return UUID(uuidString: $0.recordID) == entry.recordID
            }
            return try ProtocolV2Bridge.matchesEncryptedRecord(
                $0, queued: entry.encryptedRecord, recordID: entry.recordID,
                counter: entry.counter, writerDeviceID: deviceID
            )
        }
    }
}
