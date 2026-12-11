import Foundation

public struct RemoteCommandDaemonReceipt: Equatable, Sendable {
    public let cursor: String
    public let result: RemoteCommandResult

    public init(cursor: String, result: RemoteCommandResult) {
        self.cursor = cursor
        self.result = result
    }
}

/// Installed-daemon entry point for the remote backend. It resolves the
/// authenticated account/device binding before constructing the verifier, so
/// merely placing data in the user-writable inbox cannot activate remote
/// control on a Mac that has not completed enrollment.
public struct DaemonRemoteCommandBackend: Sendable {
    private let enrollmentStore: RemoteCommandEnrollmentStore
    private let inboxStore: RemoteCommandInboxStore
    private let stateStore: DaemonRemoteCommandStateStore
    private let jwksProvider: any RemoteCommandJWKSProvider
    private let enforcementAllowed: @Sendable () -> Bool

    public init(
        enrollmentStore: RemoteCommandEnrollmentStore,
        inboxStore: RemoteCommandInboxStore,
        stateStore: DaemonRemoteCommandStateStore,
        jwksProvider: any RemoteCommandJWKSProvider,
        enforcementAllowed: @escaping @Sendable () -> Bool = { true }
    ) {
        self.enrollmentStore = enrollmentStore
        self.inboxStore = inboxStore
        self.stateStore = stateStore
        self.jwksProvider = jwksProvider
        self.enforcementAllowed = enforcementAllowed
    }

    public func processPending(at now: Date = Date()) throws -> [RemoteCommandDaemonReceipt] {
        guard let enrollment = try enrollmentStore.load() else { return [] }
        let deliveries = try inboxStore.pendingDeliveries(maximumCount: 32)
        guard !deliveries.isEmpty else { return [] }
        let verifier = try RemoteCommandVerifier(
            configuration: RemoteCommandVerifierConfiguration(
                userID: enrollment.userID,
                deviceID: enrollment.deviceID
            ),
            jwksProvider: jwksProvider
        )
        return try DaemonRemoteCommandProcessor(
            inboxStore: inboxStore,
            verifier: verifier,
            controller: DaemonRemoteCommandController(
                store: stateStore,
                eligibility: enrollment.eligibility,
                enforcementAllowed: enforcementAllowed
            )
        ).process(deliveries, at: now)
    }

    public func reconcileResultExchange(
        _ exchange: RemoteCommandResultExchangeStore,
        at now: Date = Date()
    ) throws {
        let controller = DaemonRemoteCommandController(store: stateStore, eligibility: nil)
        let pending = try Array(stateStore.load().pendingResults.prefix(32))
        var candidates: [(
            RemoteCommandResult,
            CoordinatorRemoteCommandReceiptEnvelope
        )] = []
        for result in pending {
            if let receipt = try exchange.pendingReceipt(for: result) {
                candidates.append((result, receipt))
            }
        }
        if !candidates.isEmpty {
            let verifier = try RemoteCommandResultReceiptVerifier(jwks: jwksProvider.jwks())
            for (result, receipt) in candidates {
                do {
                    let identity = try verifier.verify(receipt, for: result, at: now)
                    try controller.markReported(identity)
                } catch is RemoteCommandReceiptVerificationError {
                    // User-controlled receipt candidates carry no authority.
                    // Removing the exact invalid entry allows the app to
                    // replace it with a fresh coordinator proof on retry.
                }
                try exchange.removeReceipt(for: result)
            }
        }
        let remaining = try Array(stateStore.load().pendingResults.prefix(32))
        try exchange.publish(remaining)
    }
}

/// Daemon-owned composition root for the remote command backend. Delivery,
/// cryptographic verification, and the atomic enforcement transaction remain
/// separate dependencies so another platform can supply different storage or
/// process boundaries without changing command policy.
public struct DaemonRemoteCommandProcessor: Sendable {
    private let inboxStore: RemoteCommandInboxStore
    private let verifier: RemoteCommandVerifier
    private let controller: DaemonRemoteCommandController

    public init(
        inboxStore: RemoteCommandInboxStore,
        verifier: RemoteCommandVerifier,
        controller: DaemonRemoteCommandController
    ) {
        self.inboxStore = inboxStore
        self.verifier = verifier
        self.controller = controller
    }

    public func processPending(at now: Date = Date()) throws -> [RemoteCommandDaemonReceipt] {
        try process(inboxStore.pendingDeliveries(maximumCount: 32), at: now)
    }

    public func process(
        _ deliveries: [PendingRemoteCommandDelivery],
        at now: Date = Date()
    ) throws -> [RemoteCommandDaemonReceipt] {
        var verified: [(PendingRemoteCommandDelivery, AuthenticatedRemoteCommand)] = []
        for delivery in deliveries {
            let envelope = try JSONEncoder().encode(delivery.envelope)
            do {
                try verified.append((
                    delivery,
                    verifier.verifiedLockoutRecord(envelope: envelope, at: now)
                ))
            } catch is RemoteCommandVerificationError {
                try inboxStore.remove(cursor: delivery.cursor)
            }
        }
        verified.sort {
            if $0.1.sequence == $1.1.sequence {
                return $0.0.cursor < $1.0.cursor
            }
            return $0.1.sequence < $1.1.sequence
        }
        var receipts: [RemoteCommandDaemonReceipt] = []
        for (delivery, command) in verified {
            let result = try controller.apply(command, at: now)
            try inboxStore.remove(cursor: delivery.cursor)
            receipts.append(RemoteCommandDaemonReceipt(cursor: delivery.cursor, result: result))
        }
        return receipts
    }
}

/// Serializes command application so replay state, the effective deadline, and
/// the result outbox are committed in one atomic state-file replacement.
public final class DaemonRemoteCommandController: @unchecked Sendable {
    private let store: DaemonRemoteCommandStateStore
    private let eligibility: RemoteCommandEligibilitySnapshot?
    private let enforcementAllowed: @Sendable () -> Bool
    private let lock = NSLock()

    public init(
        store: DaemonRemoteCommandStateStore,
        eligibility: RemoteCommandEligibilitySnapshot?,
        enforcementAllowed: @escaping @Sendable () -> Bool = { true }
    ) {
        self.store = store
        self.eligibility = eligibility
        self.enforcementAllowed = enforcementAllowed
    }

    public func apply(
        _ command: AuthenticatedRemoteCommand,
        at now: Date = Date()
    ) throws -> RemoteCommandResult {
        lock.lock()
        defer { lock.unlock() }

        var state = try store.load()
        let hadNoBinding = Self.bind(&state, to: command)
        if let existing = state.resultsByIdempotencyKey[command.idempotencyKey] {
            if hadNoBinding {
                try store.save(state)
            }
            return existing
        }

        let result = resolve(command, state: &state, at: now)
        state.resultsByIdempotencyKey[command.idempotencyKey] = result
        state.pendingResults.append(result)
        try store.save(state)
        return result
    }

    /// Binds the state to the command's user and device, resetting replay
    /// state when the binding moves. Returns whether the state had no binding.
    private static func bind(
        _ state: inout DaemonRemoteCommandState,
        to command: AuthenticatedRemoteCommand
    ) -> Bool {
        let hadNoBinding = state.enrolledUserID == nil && state.enrolledDeviceID == nil
        let bindingChanged = !hadNoBinding && (
            state.enrolledUserID != command.userID || state.enrolledDeviceID != command.deviceID
        )
        if bindingChanged {
            state.highestSequence = 0
            state.pendingResults = []
            state.resultsByIdempotencyKey = [:]
        }
        if hadNoBinding || bindingChanged {
            state.enrolledUserID = command.userID
            state.enrolledDeviceID = command.deviceID
        }
        return hadNoBinding
    }

    private func resolve(
        _ command: AuthenticatedRemoteCommand,
        state: inout DaemonRemoteCommandState,
        at now: Date
    ) -> RemoteCommandResult {
        if command.expiresAt <= now {
            return Self.result(for: command, stage: .expired, at: now)
        }
        if let rejection = rejectionCode(for: command, highestSequence: state.highestSequence) {
            return Self.result(for: command, stage: .rejected, at: now, rejectionCode: rejection)
        }
        let current = state.activeLockout.flatMap { record in
            record.scheduledUnlockAt > now ? record : nil
        }
        let effectiveDeadline = max(
            current?.scheduledUnlockAt ?? command.scheduledUnlockAt,
            command.scheduledUnlockAt
        )
        state.activeLockout = LockoutDeadlineRecord(
            lockoutStartedAt: current?.lockoutStartedAt ?? now,
            scheduledUnlockAt: effectiveDeadline,
            kind: .remoteCommand
        )
        state.highestSequence = command.sequence
        return Self.result(
            for: command,
            stage: .applied,
            at: now,
            appliedDeadline: effectiveDeadline
        )
    }

    private func rejectionCode(
        for command: AuthenticatedRemoteCommand,
        highestSequence: Int64
    ) -> RemoteCommandRejectionCode? {
        if eligibility == nil || !enforcementAllowed() {
            return .ineligible
        }
        if eligibility?.statusVersion != command.statusVersion
            || eligibility?.scheduleDigest != command.scheduleDigest {
            return .staleStatus
        }
        if command.sequence <= highestSequence {
            return .outOfOrder
        }
        return nil
    }

    private static func result(
        for command: AuthenticatedRemoteCommand,
        stage: RemoteCommandResultStage,
        at now: Date,
        rejectionCode: RemoteCommandRejectionCode? = nil,
        appliedDeadline: Date? = nil
    ) -> RemoteCommandResult {
        RemoteCommandResult(
            commandID: command.lockoutID,
            deviceID: command.deviceID,
            sequence: command.sequence,
            stage: stage,
            resolvedAt: now,
            appliedDeadline: appliedDeadline,
            rejectionCode: rejectionCode
        )
    }

    public func markReported(_ identity: RemoteCommandResultIdentity) throws {
        lock.lock()
        defer { lock.unlock() }

        var state = try store.load()
        guard state.pendingResults.contains(where: {
            $0.commandID == identity.commandID
                && $0.deviceID == identity.deviceID
                && $0.sequence == identity.sequence
        }) else {
            throw RemoteCommandResultExchangeError.resultIdentityMismatch
        }
        state.pendingResults.removeAll {
            $0.commandID == identity.commandID
                && $0.deviceID == identity.deviceID
                && $0.sequence == identity.sequence
        }
        try store.save(state)
    }
}
