import CurfewKit
import CurfewProtocols
import Foundation

public enum ProtocolV2BridgeError: Error, Equatable, Sendable {
    case invalidDate(String)
    case invalidIdentifier(String)
    case invalidRemoteOverride
    case unsupportedDSTResolution
}

/// The one conversion boundary between generated v2 wire values and Curfew's
/// app-domain values. Wire Codable behavior remains owned by CurfewProtocols.
public enum ProtocolV2Bridge {
    /// Compare the complete authenticated enrollment set without depending on response order.
    public static func sameEnrollments(
        _ reviewed: [CurfewProtocols.AccountDeviceEnrollment],
        _ current: [CurfewProtocols.AccountDeviceEnrollment]
    ) throws -> Bool {
        guard reviewed.count == current.count,
              Set(reviewed.map(\.deviceID)).count == reviewed.count,
              Set(current.map(\.deviceID)).count == current.count
        else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(reviewed.sorted { $0.deviceID < $1.deviceID }) ==
            encoder.encode(current.sorted { $0.deviceID < $1.deviceID })
    }

    public static func matchesEncryptedRecordAcceptance(
        _ response: Data, queued: Data, recordID: UUID, counter: Int, writerDeviceID: UUID
    ) throws -> Bool {
        let acceptance = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecordAcceptance.self,
            from: response
        )
        return try matchesEncryptedRecord(
            acceptance.record, queued: queued, recordID: recordID, counter: counter,
            writerDeviceID: writerDeviceID
        )
    }

    public static func matchesEncryptedRecord(
        _ remote: CurfewProtocols.EncryptedRecord, queued: Data, recordID: UUID,
        counter: Int, writerDeviceID: UUID
    ) throws -> Bool {
        let local = try JSONDecoder().decode(CurfewProtocols.EncryptedRecord.self, from: queued)
        guard local.recordID == recordID.uuidString.lowercased(), local.writerCounter == counter,
              local.writerDeviceID == writerDeviceID.uuidString.lowercased() else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(local) == encoder.encode(remote)
    }

    public static func commitmentConditionResult(
        _ value: CommitmentTimeGoalService.PreparedResult
    ) -> CurfewProtocols.CommitmentConditionResult {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let status: CurfewProtocols.ConditionResultStatus = switch value.status {
        case .pending: .pending
        case .satisfied: .satisfied
        case .unavailable: .unavailable
        }
        return CurfewProtocols.CommitmentConditionResult(
            conditionID: value.conditionID.uuidString.lowercased(),
            expiresAt: formatter.string(from: value.expiresAt),
            observedAt: formatter.string(from: value.observedAt),
            occurrenceID: value.occurrenceID.uuidString.lowercased(),
            policyVersion: value.revision, status: status
        )
    }

    public static func commitmentDeviceOffer(
        _ goal: CommitmentTimeGoal, occurrence: CommitmentOccurrenceStore.Occurrence,
        targets: [UUID]
    ) -> CurfewProtocols.CommitmentDeviceOffer {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let window = CurfewProtocols.CommitmentOccurrence(
            commitmentID: occurrence.goalID.uuidString.lowercased(),
            endsAt: formatter.string(from: occurrence.endsAt),
            occurrenceID: occurrence.occurrenceID.uuidString.lowercased(),
            policyVersion: occurrence.revision,
            startsAt: formatter.string(from: occurrence.startsAt)
        )
        return CurfewProtocols.CommitmentDeviceOffer(
            conditionID: occurrence.conditionID.uuidString.lowercased(), occurrence: window,
            restrictWhenUnavailable: goal.restrictWhenUnavailable,
            targetDeviceIDS: targets.map { $0.uuidString.lowercased() }, title: goal.title,
            trigger: goal.limit == .minimum ? .untilSatisfied : .whenSatisfied,
            verifierDeviceID: occurrence.verifierDeviceID.uuidString.lowercased()
        )
    }

    public static func releasePolicy(
        _ value: CurfewProtocols.ReleasePolicy
    ) throws -> MorningReleasePolicy {
        guard value.dstResolution.gap == .firstValidInstant,
              value.dstResolution.overlap == .firstOccurrence
        else {
            throw ProtocolV2BridgeError.unsupportedDSTResolution
        }
        switch value.kind {
        case .fixedUnlock:
            guard let localUnlockTime = value.localUnlockTime else {
                throw MorningReleasePolicyError.conflictingAuthority
            }
            return try .fixedUnlock(
                timeZone: value.timeZone,
                localUnlockTime: localUnlockTime
            )
        case .wakeCampaign:
            guard let campaignTemplateID = uuid(
                value.campaignTemplateID,
                field: "campaignTemplateId"
            ), let localStartTime = value.localStartTime
            else {
                throw MorningReleasePolicyError.conflictingAuthority
            }
            return try .wakeCampaign(
                campaignTemplateID: campaignTemplateID,
                timeZone: value.timeZone,
                localStartTime: localStartTime
            )
        }
    }

    public static func wakeStatus(
        _ value: CurfewProtocols.WakeStatus
    ) throws -> AccountWakeStatusUpdate {
        guard let campaignID = uuid(value.campaignID, field: "campaignId") else {
            throw ProtocolV2BridgeError.invalidIdentifier("campaignId")
        }
        let selectedDeviceIDs = try value.selectedDeviceIDS.map { identifier in
            guard let value = uuid(identifier, field: "selectedDeviceIds") else {
                throw ProtocolV2BridgeError.invalidIdentifier("selectedDeviceIds")
            }
            return value
        }
        return try AccountWakeStatusUpdate(
            campaignID: campaignID,
            state: wakeState(value.state),
            attemptNumber: value.attemptNumber,
            selectedDeviceIDs: selectedDeviceIDs,
            statusVersion: value.statusVersion,
            updatedAt: date(value.updatedAt, field: "updatedAt")
        )
    }

    public static func remoteOverride(
        _ value: CurfewProtocols.RemoteOverride
    ) throws -> AccountRemoteOverride {
        guard let overrideID = uuid(value.overrideID, field: "overrideId"),
              let requestID = uuid(value.requestID, field: "requestId"),
              (5 ... 60).contains(value.durationMinutes),
              !value.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw ProtocolV2BridgeError.invalidRemoteOverride
        }
        let targetDeviceIDs = try value.targetDeviceIDS.map { identifier in
            guard let value = uuid(identifier, field: "targetDeviceIds") else {
                throw ProtocolV2BridgeError.invalidIdentifier("targetDeviceIds")
            }
            return value
        }
        guard !targetDeviceIDs.isEmpty,
              Set(targetDeviceIDs).count == targetDeviceIDs.count
        else {
            throw ProtocolV2BridgeError.invalidRemoteOverride
        }
        return try AccountRemoteOverride(
            overrideID: overrideID,
            requestID: requestID,
            targetDeviceIDs: targetDeviceIDs,
            reason: value.reason,
            durationMinutes: value.durationMinutes,
            startsAt: date(value.startsAt, field: "startsAt"),
            authorizedBy: authorization(value.authorizedBy),
            status: overrideStatus(value.status)
        )
    }

    private static func wakeState(
        _ value: CurfewProtocols.WakeCampaignState
    ) -> AccountWakeCampaignState {
        switch value {
        case .scheduled: .scheduled
        case .ringingAttempt: .ringingAttempt
        case .quietInterval: .quietInterval
        case .satisfied: .satisfied
        case .overridden: .overridden
        }
    }

    private static func authorization(
        _ value: CurfewProtocols.AuthorizedBy
    ) -> AccountRemoteOverride.AuthorizedBy {
        switch value {
        case .freshWebAal2: .freshWebAAL2
        case .mcpUserApproval: .mcpUserApproval
        case .mcpPreauthorizedClient: .mcpPreauthorizedClient
        }
    }

    private static func overrideStatus(
        _ value: CurfewProtocols.OverrideStatus
    ) -> AccountRemoteOverride.Status {
        switch value {
        case .active: .active
        case .expired: .expired
        case .cancelled: .cancelled
        }
    }

    private static func uuid(_ value: String?, field _: String) -> UUID? {
        value.flatMap(UUID.init(uuidString:))
    }

    private static func date(_ value: String, field: String) throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let result = formatter.date(from: value) {
            return result
        }
        formatter.formatOptions = [.withInternetDateTime]
        guard let result = formatter.date(from: value) else {
            throw ProtocolV2BridgeError.invalidDate(field)
        }
        return result
    }
}
