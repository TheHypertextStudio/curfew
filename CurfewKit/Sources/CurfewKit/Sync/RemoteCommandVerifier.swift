import CryptoKit
import Foundation

public struct RemoteCommandVerifierConfiguration: Equatable, Sendable {
    public let userID: String
    public let deviceID: UUID
    public let coordinatorAudience: String

    public init(
        userID: String,
        deviceID: UUID,
        coordinatorAudience: String = "curfew-device-agent"
    ) {
        self.userID = userID
        self.deviceID = deviceID
        self.coordinatorAudience = coordinatorAudience
    }
}

public enum RemoteCommandVerificationError: Error, Equatable {
    case malformedEnvelope
    case malformedJWS
    case invalidHeader
    case unknownKey
    case invalidKey
    case invalidSignature
    case invalidCommand
    case invalidAudience
    case nonTargetDevice
    case expired
    case invalidClock
    case unresolvedDeadline

    init(_ failure: ES256CompactJWS.Failure) {
        switch failure {
        case .malformedJWS: self = .malformedJWS
        case .invalidHeader: self = .invalidHeader
        case .unknownKey: self = .unknownKey
        case .invalidKey: self = .invalidKey
        case .invalidSignature: self = .invalidSignature
        }
    }
}

public struct RemoteCommandVerifier: Sendable {
    private let configuration: RemoteCommandVerifierConfiguration
    private let jwks: RemoteCommandJWKS
    private let nextScheduledUnlock: @Sendable (Date) -> Date?

    public init(
        configuration: RemoteCommandVerifierConfiguration,
        jwksProvider: any RemoteCommandJWKSProvider,
        nextScheduledUnlock: @escaping @Sendable (Date) -> Date? = { _ in nil }
    ) throws {
        guard !configuration.userID.isEmpty, configuration.userID.count <= 128 else {
            throw RemoteCommandVerificationError.invalidCommand
        }
        self.configuration = configuration
        self.jwks = try jwksProvider.jwks()
        self.nextScheduledUnlock = nextScheduledUnlock
    }

    public func verifiedLockoutRecord(
        envelope data: Data,
        at now: Date = Date()
    ) throws -> AuthenticatedRemoteCommand {
        let envelope: SignedRemoteLockoutCommandEnvelope
        do {
            envelope = try JSONDecoder().decode(SignedRemoteLockoutCommandEnvelope.self, from: data)
        } catch {
            throw RemoteCommandVerificationError.malformedEnvelope
        }

        let payloadData = try ES256CompactJWS.verifiedPayload(
            envelope.compactJWS,
            expectedType: "curfew-command+jwt",
            jwks: jwks
        ).mapError(RemoteCommandVerificationError.init).get()

        let payload: RemoteLockoutCommandPayload
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            payload = try decoder.decode(RemoteLockoutCommandPayload.self, from: payloadData)
        } catch {
            throw RemoteCommandVerificationError.invalidCommand
        }
        try validate(payload, at: now)

        let scheduledUnlockAt = try scheduledUnlock(for: payload.deadlinePolicy, at: now)

        return AuthenticatedRemoteCommand(
            lockoutID: payload.commandID,
            idempotencyKey: payload.idempotencyKey,
            userID: payload.userID,
            deviceID: payload.deviceID,
            sequence: payload.sequence,
            scheduledUnlockAt: scheduledUnlockAt,
            issuedAt: payload.issuedAt,
            expiresAt: payload.expiresAt,
            nonce: payload.nonce,
            statusVersion: payload.statusVersion,
            scheduleDigest: payload.scheduleDigest
        )
    }

    private func scheduledUnlock(
        for policy: RemoteLockoutDeadlinePolicy,
        at now: Date
    ) throws -> Date {
        switch policy {
        case .fixedDuration(let seconds):
            guard (300 ... 43200).contains(seconds) else {
                throw RemoteCommandVerificationError.invalidCommand
            }
            return now.addingTimeInterval(TimeInterval(seconds))
        case .nextScheduledUnlock:
            guard let resolved = nextScheduledUnlock(now), resolved > now else {
                throw RemoteCommandVerificationError.unresolvedDeadline
            }
            return resolved
        }
    }

    private func validate(_ payload: RemoteLockoutCommandPayload, at now: Date) throws {
        guard payload.kind == "lock_device",
              payload.userID == configuration.userID,
              !payload.userID.isEmpty,
              payload.userID.count <= 128,
              payload.sequence >= 1,
              payload.statusVersion >= 0,
              Self.matchesEntropy(payload.idempotencyKey),
              Self.matchesEntropy(payload.nonce),
              Self.matchesSHA256(payload.scheduleDigest)
        else {
            throw RemoteCommandVerificationError.invalidCommand
        }
        guard payload.coordinatorAudience == configuration.coordinatorAudience else {
            throw RemoteCommandVerificationError.invalidAudience
        }
        guard payload.deviceID == configuration.deviceID else {
            throw RemoteCommandVerificationError.nonTargetDevice
        }
        guard payload.expiresAt > now else {
            throw RemoteCommandVerificationError.expired
        }
        guard payload.expiresAt > payload.issuedAt,
              payload.expiresAt.timeIntervalSince(payload.issuedAt) <= 300,
              payload.issuedAt <= now.addingTimeInterval(60)
        else {
            throw RemoteCommandVerificationError.invalidClock
        }
    }

    private static func matchesEntropy(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9_-]{22,86}$", options: .regularExpression) != nil
    }

    private static func matchesSHA256(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil
    }
}
