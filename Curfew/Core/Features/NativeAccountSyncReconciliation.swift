import CurfewKit
import CurfewProtocolBridge
import CurfewProtocols
import Foundation
import OSLog

private let commitmentSyncLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "commitment-verification"
)

@MainActor
extension NativeAccountSyncTransport {
    func openAccountSocket(
        deviceID: UUID,
        generation: Int
    ) async throws -> any AccountSyncSocketConnection {
        let credentials = try currentCredentials(deviceID: deviceID)
        do {
            return try await authorizedHTTP.openSocket(
                deviceID: deviceID,
                accessToken: credentials.accessToken,
                signingPrivateKey: credentials.keys.signingPrivateKey
            )
        } catch NativeAccountSyncError.rejected(401) {
            guard isCurrentConnection(generation) else { throw CancellationError() }
            try await refreshAccessToken(rejectedAccessToken: credentials.accessToken)
            guard isCurrentConnection(generation) else { throw CancellationError() }
            let refreshed = try currentCredentials(deviceID: deviceID)
            return try await authorizedHTTP.openSocket(
                deviceID: deviceID,
                accessToken: refreshed.accessToken,
                signingPrivateKey: refreshed.keys.signingPrivateKey
            )
        }
    }

    func pollOnce(deviceID: UUID) async {
        let generation = connectionGeneration
        for channel: AccountSyncReconciliationSchedule.Channel in [
            .overrides,
            .results,
            .peers,
            .wake,
            .commands,
            .settings,
            .commitments
        ] {
            guard isCurrentConnection(generation) else { return }
            await pollWithRefresh(
                deviceID: deviceID,
                channel: Self.healthChannel(channel),
                generation: generation
            ) { [self] in
                try await reconcile(channel, deviceID: deviceID, generation: generation)
            }
        }
    }

    @discardableResult
    func pollWithRefresh(
        deviceID _: UUID,
        channel: AccountHealthChannel,
        generation: Int,
        operation: @MainActor () async throws -> Void
    ) async -> Bool {
        guard isCurrentConnection(generation) else { return false }
        let rejectedAccessToken = try? storedAccessToken()
        do {
            try await operation()
            guard isCurrentConnection(generation) else { return false }
            recordSuccessfulOperation(channel)
            return true
        } catch NativeAccountSyncError.rejected(401) {
            guard isCurrentConnection(generation) else { return false }
            do {
                try await refreshAccessToken(rejectedAccessToken: rejectedAccessToken)
                guard isCurrentConnection(generation) else { return false }
                try await operation()
                guard isCurrentConnection(generation) else { return false }
                recordSuccessfulOperation(channel)
                return true
            } catch {
                guard isCurrentConnection(generation) else { return false }
                recordPollFailure(error, channel: channel)
            }
        } catch {
            guard isCurrentConnection(generation) else { return false }
            recordPollFailure(error, channel: channel)
        }
        return false
    }

    func refreshAccessToken(rejectedAccessToken: String?) async throws {
        try Task.checkCancellation()
        if let rejectedAccessToken,
           try storedAccessToken() != rejectedAccessToken {
            return
        }
        if let tokenRefreshTask {
            try await tokenRefreshTask.value
            return
        }
        let task = Task { [tokenRefresher] in
            try await tokenRefresher.refresh()
        }
        tokenRefreshTask = task
        tokenRefreshGeneration += 1
        let generation = tokenRefreshGeneration
        defer {
            if generation == tokenRefreshGeneration {
                tokenRefreshTask = nil
            }
        }
        try await task.value
    }

    private func storedAccessToken() throws -> String {
        guard let tokenData = try secretStore.data(for: "oauth-access-token"),
              let accessToken = String(data: tokenData, encoding: .utf8)
        else { throw NativeAccountSyncError.missingCredentials }
        return accessToken
    }

    func currentCredentials(
        deviceID: UUID
    ) throws -> (accessToken: String, keys: AccountDeviceKeyMaterial) {
        guard let keys = try keyStore.load(deviceID: deviceID)
        else { throw NativeAccountSyncError.missingCredentials }
        return try (storedAccessToken(), keys)
    }

    func fetchRemoteOverride(deviceID: UUID) async throws -> AccountRemoteOverride? {
        let credentials = try currentCredentials(deviceID: deviceID)
        return try await authorizedHTTP.get(
            path: "/sync/remote-overrides/active",
            deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ).map { data in
            try NativeAccountSyncWireMapper.remoteOverride(RemoteOverride(data: data))
        }
    }

    func reconcile(
        _ channel: AccountSyncReconciliationSchedule.Channel,
        deviceID: UUID,
        generation: Int
    ) async throws {
        guard isCurrentConnection(generation) else { return }
        if channel == .results, try resultExchangeStore.pendingResults().isEmpty,
           try encryptedOutbox(deviceID: deviceID).pending().isEmpty {
            return
        }
        switch channel {
        case .overrides:
            let remoteOverride = try await fetchRemoteOverride(deviceID: deviceID)
            guard isCurrentConnection(generation) else { return }
            onRemoteOverride?(remoteOverride)
        case .commitments:
            try await refreshCommitmentResults(deviceID: deviceID, generation: generation)
        case .results:
            try await publishEncryptedRecords(deviceID: deviceID, generation: generation)
            try await reconcilePendingResults(deviceID: deviceID, generation: generation)
        case .peers:
            let credentials = try currentCredentials(deviceID: deviceID)
            try await distributeRootKey(
                deviceID: deviceID,
                accessToken: credentials.accessToken,
                keys: credentials.keys,
                generation: generation
            )
        case .commands:
            try await reconcilePendingResults(deviceID: deviceID, generation: generation)
            guard isCurrentConnection(generation) else { throw CancellationError() }
            try await reconcileStateRead(channel, deviceID: deviceID, generation: generation)
        case .wake:
            try await reconcileStateRead(channel, deviceID: deviceID, generation: generation)
        case .settings:
            try await readSettingsRecords(deviceID: deviceID, generation: generation)
        }
    }

    private func refreshCommitmentResults(deviceID: UUID, generation: Int) async throws {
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

    private func readSettingsRecords(deviceID: UUID, generation: Int) async throws {
        let credentials = try currentCredentials(deviceID: deviceID)
        guard let data = try await authorizedHTTP.get(
            path: "/sync/records",
            deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), isCurrentConnection(generation) else { throw NativeAccountSyncError.invalidResponse }
        let records = try JSONDecoder().decode([CurfewProtocols.EncryptedRecord].self, from: data)
            .filter { $0.namespace == .accountSettings }
        guard !records.isEmpty else {
            onEncryptedSettingsRead?(now())
            return
        }
        guard let peerData = try await authorizedHTTP.get(
            path: "/sync/devices",
            deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), isCurrentConnection(generation) else { throw NativeAccountSyncError.invalidResponse }
        let peers = try JSONDecoder().decode(
            [CurfewProtocols.AccountDeviceEnrollment].self,
            from: peerData
        )
        let ledger = AccountSettingsVersionLedger(secretStore: secretStore)
        // Every record must verify, decrypt, validate, and pass the rollback
        // check before any of them reaches the schedule.
        let accepted = try records.compactMap { record in
            try acceptedSettingsRecord(
                record, peers: peers, accountRootKey: credentials.keys.accountRootKey,
                ledger: ledger
            )
        }
        guard isCurrentConnection(generation) else { return }
        if let newest = accepted.max(by: { ($0.record.updatedAt, $0.record.version) <
                ($1.record.updatedAt, $1.record.version)
        }) {
            onRemoteSchedule?(newest.schedule)
            for entry in accepted {
                try ledger.accept(entry.record)
            }
        }
        onEncryptedSettingsRead?(now())
    }

    private func acceptedSettingsRecord(
        _ record: CurfewProtocols.EncryptedRecord,
        peers: [CurfewProtocols.AccountDeviceEnrollment],
        accountRootKey: Data,
        ledger: AccountSettingsVersionLedger
    ) throws -> (record: AccountEncryptedRecord, schedule: WeeklySchedule)? {
        guard let writer = peers.first(where: {
            $0.deviceID == record.writerDeviceID && $0.keyEpoch == record.keyEpoch
        }) else { throw NativeAccountSyncError.invalidResponse }
        let decoded = try AccountEncryptedRecord.fromWire(record)
        let plaintext = try AccountRecordCrypto().openPlaintext(
            decoded,
            accountRootKey: accountRootKey,
            signingPublicKey: AccountPublicKeyJWK(
                xCoordinate: writer.signingPublicKeyJwk.x,
                yCoordinate: writer.signingPublicKeyJwk.y
            )
        )
        let schedule = try AccountSettingsSchedulePayload.schedule(from: plaintext)
        return try ledger.check(decoded) == .apply ? (decoded, schedule) : nil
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
            let response: Data
            do {
                response = try await self.authorizedHTTP.post(
                    path: "/sync/records", body: entry.encryptedRecord, deviceID: deviceID,
                    accessToken: credentials.accessToken,
                    signingPrivateKey: credentials.keys.signingPrivateKey
                )
            } catch NativeAccountSyncError.rejected(409) {
                guard try await self.alreadyAccepted(
                    entry, deviceID: deviceID, generation: generation, credentials: credentials
                ) else { throw NativeAccountSyncError.invalidResponse }
                return
            }
            guard self.isCurrentConnection(generation),
                  try ProtocolV2Bridge.matchesEncryptedRecordAcceptance(
                      response,
                      queued: entry.encryptedRecord,
                      recordID: entry.recordID,
                      counter: entry.counter,
                      writerDeviceID: deviceID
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
        ), data.count <= 2_097_152 else { throw NativeAccountSyncError.invalidResponse }
        let records = try JSONDecoder().decode([CurfewProtocols.EncryptedRecord].self, from: data)
        guard isCurrentConnection(generation) else { throw CancellationError() }
        return try records.contains {
            try ProtocolV2Bridge.matchesEncryptedRecord(
                $0, queued: entry.encryptedRecord, recordID: entry.recordID,
                counter: entry.counter, writerDeviceID: deviceID
            )
        }
    }

    private func reconcilePendingResults(deviceID: UUID, generation: Int) async throws {
        guard isCurrentConnection(generation) else { throw CancellationError() }
        if let resultPublicationTask {
            try await resultPublicationTask.value
            return
        }
        guard try !resultExchangeStore.pendingResults().isEmpty else { return }
        resultPublicationGeneration += 1
        let publication = resultPublicationGeneration
        let task = Task { [weak self] in
            guard let self else { throw CancellationError() }
            defer {
                if publication == resultPublicationGeneration {
                    resultPublicationTask = nil
                }
            }
            guard isCurrentConnection(generation) else { throw CancellationError() }
            let credentials = try currentCredentials(deviceID: deviceID)
            try await publishPendingRemoteCommandResults(
                deviceID: deviceID, accessToken: credentials.accessToken,
                signingPrivateKey: credentials.keys.signingPrivateKey, generation: generation
            )
        }
        resultPublicationTask = task
        try await task.value
    }

    private func reconcileStateRead(
        _ channel: AccountSyncReconciliationSchedule.Channel,
        deviceID: UUID,
        generation: Int
    ) async throws {
        let credentials = try currentCredentials(deviceID: deviceID)
        let path = channel == .wake ? "/sync/wake/status" : "/sync/remote-control/commands"
        guard let data = try await authorizedHTTP.get(
            path: path,
            deviceID: deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), isCurrentConnection(generation) else { return }
        if channel == .wake {
            try onWakeStatus?(NativeAccountSyncWireMapper.wakeStatus(WakeStatus(data: data)))
        } else {
            for delivery in try NativeAccountSyncWireMapper
                .remoteCommandDeliveries(RemoteCommandDeliveryBatch(data: data)) {
                try inboxStore.stage(delivery)
            }
        }
    }

    private func publishPendingRemoteCommandResults(
        deviceID: UUID,
        accessToken: String,
        signingPrivateKey: Data,
        generation: Int
    ) async throws {
        let pending = try resultExchangeStore.pendingResults()
        try publishedResults.removeAll {
            try !pending.contains($0.result) || resultExchangeStore.pendingReceipt(for: $0.result)
                != $0.receipt
        }
        for result in pending where !publishedResults.contains(where: { $0.result == result }) {
            guard isCurrentConnection(generation) else { return }
            guard result.deviceID == deviceID else {
                throw NativeAccountSyncError.invalidResponse
            }
            onRemoteCommandResult?(result)
            let wire = try NativeAccountSyncWireMapper.remoteCommandResult(result)
            let response = try await authorizedHTTP.post(
                path: "/sync/remote-control/commands/result",
                body: wire.jsonData(),
                deviceID: deviceID,
                accessToken: accessToken,
                signingPrivateKey: signingPrivateKey
            )
            guard isCurrentConnection(generation) else { return }
            let receipt = try CurfewProtocols.SignedRemoteCommandResultReceiptEnvelope
                .decodeValidated(response)
            let candidate = CoordinatorRemoteCommandReceiptEnvelope(
                compactJWS: receipt.compactJws
            )
            try resultExchangeStore.recordReceipt(candidate, for: result)
            publishedResults.append((result, candidate))
        }
    }

    private func distributeRootKey(
        deviceID: UUID,
        accessToken: String,
        keys: AccountDeviceKeyMaterial,
        generation: Int
    ) async throws {
        guard let data = try await authorizedHTTP.get(
            path: "/sync/devices",
            deviceID: deviceID,
            accessToken: accessToken,
            signingPrivateKey: keys.signingPrivateKey
        ), isCurrentConnection(generation) else { return }
        let devices = try JSONDecoder().decode(
            [CurfewProtocols.AccountDeviceEnrollment].self,
            from: data
        )
        for peer in devices where peer.deviceID != deviceID.uuidString.lowercased() {
            guard isCurrentConnection(generation) else { return }
            let fingerprint = "\(peer.deviceID):\(peer.keyEpoch):\(peer.enrolledAt)"
            guard !distributedPeerEpochs.contains(fingerprint) else { continue }
            let envelope = try AccountRootKeyEnvelopeCrypto.seal(
                rootKey: keys.accountRootKey,
                recipient: peer,
                createdAt: Date()
            )
            try await authorizedHTTP.put(
                path: "/sync/devices/\(peer.deviceID)/root-key-envelope",
                body: envelope.jsonData(),
                deviceID: deviceID,
                accessToken: accessToken,
                signingPrivateKey: keys.signingPrivateKey
            )
            guard isCurrentConnection(generation) else { return }
            distributedPeerEpochs.insert(fingerprint)
        }
    }
}
