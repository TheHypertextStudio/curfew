@testable import CurfewKit
import CurfewProtocolBridge
import CurfewProtocols
import XCTest

final class CurfewProtocolBridgeTests: XCTestCase {
    private let campaignID = "018f4f45-cafe-7f00-9a82-e47805fb4d34"
    private let deviceID = "018f4f45-cafe-7f00-9a82-e47805fb4d35"

    func testEnrollmentReviewDetectsChangedKeysAndEpochs() throws {
        let key = AccountPublicKeyJWK(crv: .p256, kty: .ec, x: "first", y: "second")
        let enrolled = CurfewProtocols.AccountDeviceEnrollment(
            deviceID: deviceID, encryptionPublicKeyJwk: key,
            enrolledAt: "2026-11-01T00:00:00Z", keyEpoch: 1,
            protocolVersion: "0.0.15", signingPublicKeyJwk: key
        )
        XCTAssertTrue(try ProtocolV2Bridge.sameEnrollments([enrolled], [enrolled]))
        XCTAssertFalse(try ProtocolV2Bridge.sameEnrollments(
            [enrolled],
            [enrolled.with(keyEpoch: 2)]
        ))
        XCTAssertFalse(try ProtocolV2Bridge.sameEnrollments(
            [enrolled], [enrolled.with(signingPublicKeyJwk: key.with(x: "changed"))]
        ))
        XCTAssertFalse(try ProtocolV2Bridge.sameEnrollments([enrolled], []))
        XCTAssertFalse(try ProtocolV2Bridge.sameEnrollments([enrolled], [enrolled, enrolled]))
        let other = enrolled.with(deviceID: campaignID)
        XCTAssertTrue(try ProtocolV2Bridge.sameEnrollments([enrolled, other], [other, enrolled]))
    }

    func testDeviceOfferCarriesOnlySharedRuleAndSelectedTargets() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CommitmentOccurrenceStore(
            url: directory
                .appendingPathComponent("occurrences.json")
        )
        let start = Date(timeIntervalSince1970: 1_793_635_200)
        let device = try XCTUnwrap(UUID(uuidString: deviceID))
        let occurrence = try store.activate(
            goalID: XCTUnwrap(UUID(uuidString: campaignID)),
            revision: 2,
            startsAt: start,
            endsAt: start.addingTimeInterval(3600),
            verifierDeviceID: device
        )
        let goal = try CommitmentTimeGoal(
            id: occurrence.goalID,
            revision: 2,
            title: "Focused time",
            schedule: CommitmentSchedule(
                weekdays: [.monday],
                startMinute: 0,
                endMinute: 0,
                timeZoneIdentifier: "UTC"
            ),
            targetMilliseconds: 7_200_000,
            limit: .minimum,
            filter: .init(categoryID: "private-category"),
            restrictWhenUnavailable: true
        )
        let offer = ProtocolV2Bridge.commitmentDeviceOffer(
            goal,
            occurrence: occurrence,
            targets: [device]
        )
        XCTAssertEqual(
            offer.occurrence.occurrenceID,
            occurrence.occurrenceID.uuidString.lowercased()
        )
        XCTAssertEqual(offer.conditionID, occurrence.conditionID.uuidString.lowercased())
        XCTAssertEqual(offer.verifierDeviceID, deviceID)
        XCTAssertEqual(offer.targetDeviceIDS, [deviceID])
        XCTAssertEqual(offer.trigger, .untilSatisfied)
        let encoded = try XCTUnwrap(String(bytes: JSONEncoder().encode(offer), encoding: .utf8))
        XCTAssertFalse(encoded.contains("private-category"))
    }

    func testReleasedUnlockTargetScopesRemainDistinct() {
        XCTAssertEqual(CurfewOAuthScope.curfewUnlockDevice.rawValue, "curfew:unlock:device")
        XCTAssertEqual(CurfewOAuthScope.curfewUnlockAll.rawValue, "curfew:unlock:all")
    }

    func testGeneratedWakePolicyMapsWithoutInventingFields() throws {
        let generated = CurfewProtocols.ReleasePolicy(
            dstResolution: .init(gap: .firstValidInstant, overlap: .firstOccurrence),
            kind: .wakeCampaign,
            localUnlockTime: nil,
            timeZone: "America/Los_Angeles",
            campaignTemplateID: campaignID,
            localStartTime: "07:30"
        )

        let local = try ProtocolV2Bridge.releasePolicy(generated)

        XCTAssertEqual(local.kind, .wakeCampaign)
        XCTAssertEqual(local.campaignTemplateID?.uuidString.lowercased(), campaignID)
        XCTAssertNil(local.localUnlockTime)
    }

    func testGeneratedWakeStatusMapsAsAuthenticatedServerMetadata() throws {
        let generatedStatus = CurfewProtocols.WakeStatus(
            attemptNumber: 1,
            campaignID: campaignID,
            selectedDeviceIDS: [deviceID],
            state: .ringingAttempt,
            statusVersion: 4,
            updatedAt: "2027-01-15T15:31:00Z"
        )
        let local = try ProtocolV2Bridge.wakeStatus(generatedStatus)

        XCTAssertEqual(local.campaignID.uuidString.lowercased(), campaignID)
        XCTAssertEqual(local.state, .ringingAttempt)
        XCTAssertEqual(local.statusVersion, 4)
    }

    func testGeneratedRemoteOverrideMapsAuthorizationAndBounds() throws {
        let generated = CurfewProtocols.RemoteOverride(
            authorizedBy: .mcpUserApproval,
            durationMinutes: 15,
            overrideID: "018f4f45-cafe-7f00-9a82-e47805fb4d36",
            reason: "Freshly approved override",
            requestID: "018f4f45-cafe-7f00-9a82-e47805fb4d37",
            startsAt: "2027-01-15T15:33:00Z",
            status: .active,
            targetDeviceIDS: [deviceID]
        )

        let local = try ProtocolV2Bridge.remoteOverride(generated)

        XCTAssertEqual(local.authorizedBy, .mcpUserApproval)
        XCTAssertEqual(local.durationMinutes, 15)
        XCTAssertEqual(local.targetDeviceIDs.first?.uuidString.lowercased(), deviceID)
    }

    func testRejectsMalformedWakeStatusIdentifier() {
        let status = CurfewProtocols.WakeStatus(
            attemptNumber: 0,
            campaignID: "not-a-uuid",
            selectedDeviceIDS: [deviceID],
            state: .scheduled,
            statusVersion: 1,
            updatedAt: "2027-01-15T15:30:00Z"
        )
        XCTAssertThrowsError(try ProtocolV2Bridge.wakeStatus(status))
    }

    func testEncryptedRecordAcceptanceMustMatchQueuedCiphertext() throws {
        let record = CurfewProtocols.EncryptedRecord(
            aadDigest: "digest", cipherSuite: .aes256Gcm, ciphertext: "ciphertext", keyEpoch: 1,
            namespace: .policy, nonce: "nonce", recordID: campaignID, signature: "signature",
            signatureAlgorithm: .es256P1363Sha256, updatedAt: "2026-11-07T16:00:00Z",
            version: 1, writerCounter: 1, writerDeviceID: deviceID
        )
        let acceptance = CurfewProtocols.EncryptedRecordAcceptance(
            epochDisposition: .current, record: record, signatureDisposition: .valid,
            versionDisposition: .nextVersion, writerDisposition: .monotonic
        )
        let encoded = try JSONEncoder().encode(record)
        XCTAssertTrue(try ProtocolV2Bridge.matchesEncryptedRecordAcceptance(
            JSONEncoder().encode(acceptance), queued: encoded,
            recordID: XCTUnwrap(UUID(uuidString: campaignID)), counter: 1,
            writerDeviceID: XCTUnwrap(UUID(uuidString: deviceID))
        ))
        XCTAssertFalse(try ProtocolV2Bridge.matchesEncryptedRecordAcceptance(
            JSONEncoder().encode(acceptance), queued: encoded,
            recordID: XCTUnwrap(UUID(uuidString: campaignID)), counter: 2,
            writerDeviceID: XCTUnwrap(UUID(uuidString: deviceID))
        ))
        let changed = record.with(ciphertext: "different")
        XCTAssertFalse(try ProtocolV2Bridge.matchesEncryptedRecordAcceptance(
            JSONEncoder().encode(acceptance), queued: JSONEncoder().encode(changed),
            recordID: XCTUnwrap(UUID(uuidString: campaignID)), counter: 1,
            writerDeviceID: XCTUnwrap(UUID(uuidString: deviceID))
        ))
    }

    func testDocketObservationMapsToOccurrenceBoundWireResult() throws {
        let occurrence = try XCTUnwrap(UUID(uuidString: campaignID))
        let condition = try XCTUnwrap(UUID(uuidString: deviceID))
        let observed = Date(timeIntervalSince1970: 1_793_635_200)
        let prepared = CommitmentTimeGoalService.PreparedResult(
            occurrenceID: occurrence, conditionID: condition, revision: 3, status: .satisfied,
            observedAt: observed, expiresAt: observed.addingTimeInterval(300)
        )
        let result = ProtocolV2Bridge.commitmentConditionResult(prepared)
        XCTAssertEqual(result.occurrenceID, campaignID)
        XCTAssertEqual(result.conditionID, deviceID)
        XCTAssertEqual(result.policyVersion, 3)
        XCTAssertEqual(result.status, .satisfied)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        XCTAssertEqual(formatter.date(from: result.observedAt), observed)
        let pending = CommitmentTimeGoalService.PreparedResult(
            occurrenceID: occurrence, conditionID: condition, revision: 3, status: .pending,
            observedAt: observed, expiresAt: observed.addingTimeInterval(300)
        )
        XCTAssertEqual(ProtocolV2Bridge.commitmentConditionResult(pending).status, .pending)
        let unavailable = CommitmentTimeGoalService.PreparedResult(
            occurrenceID: occurrence, conditionID: condition, revision: 3, status: .unavailable,
            observedAt: observed, expiresAt: observed.addingTimeInterval(300)
        )
        XCTAssertEqual(ProtocolV2Bridge.commitmentConditionResult(unavailable).status, .unavailable)
    }
}
