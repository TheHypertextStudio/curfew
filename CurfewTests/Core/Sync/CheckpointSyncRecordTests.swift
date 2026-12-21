import CryptoKit
@testable import Curfew
import CurfewKit
import CurfewProtocols
import Foundation
import XCTest

final class CheckpointSyncRecordTests: XCTestCase {
    private func makeKeys() -> AccountDeviceKeyMaterial {
        AccountDeviceKeyMaterial(
            accountRootKey: Data((0 ..< 32).map(UInt8.init)),
            signingPrivateKey: P256.Signing.PrivateKey().rawRepresentation,
            encryptionPrivateKey: P256.KeyAgreement.PrivateKey().rawRepresentation
        )
    }

    func testDefinitionRoundTripsMorningAndEveningEncryptedRecords() throws {
        let keys = makeKeys()
        let deviceID = UUID()
        let prompts = [
            ReflectionPrompt(text: "How did today go?", kind: .rating, ratingMax: 5),
            ReflectionPrompt(text: "Pick a mood", kind: .mood),
            ReflectionPrompt(text: "One line for tomorrow", kind: .text)
        ]
        let original = CheckpointSyncCodec.definitionPayload(gate: .evening, prompts: prompts)
        let recordID = try XCTUnwrap(UUID(uuidString: original.id))
        let sealed = try AccountRecordCrypto().seal(
            original,
            namespace: .checkpoints,
            recordID: recordID,
            version: 1,
            writerCounter: 1,
            writerDeviceID: deviceID,
            keyEpoch: 1,
            updatedAt: Date(timeIntervalSince1970: 1_764_500_000),
            keys: keys
        )
        let decodedWire = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self,
            from: sealed.wireRecord().jsonData()
        )
        XCTAssertEqual(decodedWire.namespace, .checkpoints)

        let opened = try AccountRecordCrypto().openPlaintext(
            AccountEncryptedRecord.fromWire(decodedWire),
            accountRootKey: keys.accountRootKey,
            signingPublicKey: keys.signingPublicKey
        )
        let decoded = try CheckpointSyncCodec.decodeDefinition(opened)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.trigger.kind, CheckpointTriggerV1Kind.bedtime)
        XCTAssertEqual(
            decoded.questions.map(\.kind),
            [CheckpointQuestionV1Kind.rating, .choice, .text]
        )
        XCTAssertEqual(decoded.questions[0].scaleMax, 5)
        XCTAssertEqual(decoded.questions[1].options, ReflectionMood.allCases.map(\.rawValue))
    }

    private func makeSampleReflection(timestamp: Date) -> Reflection {
        Reflection(
            timestamp: timestamp,
            gate: .morning,
            answers: [
                ReflectionAnswer(
                    promptID: UUID(),
                    promptTextSnapshot: "Energy?",
                    value: .rating(value: 4, scale: 5)
                ),
                ReflectionAnswer(
                    promptID: UUID(),
                    promptTextSnapshot: "Mood?",
                    value: .mood(.good)
                ),
                ReflectionAnswer(
                    promptID: UUID(),
                    promptTextSnapshot: "Empty",
                    value: .text("   ")
                ),
                ReflectionAnswer(
                    promptID: UUID(),
                    promptTextSnapshot: "Note",
                    value: .text("Ready to ship.")
                )
            ]
        )
    }

    func testReflectionEntryUsesLocalDateOmitsBlankTextAndRoundTripsEncrypted() throws {
        let keys = makeKeys()
        let deviceID = UUID()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let timestamp = try XCTUnwrap(
            ISO8601DateFormatter().date(from: "2026-11-30T02:00:00Z")
        )
        let reflection = makeSampleReflection(timestamp: timestamp)

        let payload = CheckpointSyncCodec.entryPayload(from: reflection, calendar: calendar)
        XCTAssertEqual(payload.askedOn, "2026-11-29")
        XCTAssertEqual(payload.answers.count, 3)

        let sealed = try AccountRecordCrypto().seal(
            payload,
            namespace: .checkpointEntries,
            recordID: reflection.id,
            version: 1,
            writerCounter: 2,
            writerDeviceID: deviceID,
            keyEpoch: 1,
            updatedAt: timestamp,
            keys: keys
        )
        let decodedWire = try JSONDecoder().decode(
            CurfewProtocols.EncryptedRecord.self,
            from: sealed.wireRecord().jsonData()
        )
        XCTAssertEqual(decodedWire.namespace, .checkpointEntries)

        let opened = try AccountRecordCrypto().openPlaintext(
            AccountEncryptedRecord.fromWire(decodedWire),
            accountRootKey: keys.accountRootKey,
            signingPublicKey: keys.signingPublicKey
        )
        let decoded = try CheckpointSyncCodec.decodeEntry(opened)
        XCTAssertEqual(decoded.id, reflection.id.uuidString.lowercased())
        XCTAssertEqual(decoded.status, EntryStatus.answered)
        XCTAssertEqual(decoded.askedOn, "2026-11-29")
    }

    func testTamperedCheckpointRecordFailsVerification() throws {
        let keys = makeKeys()
        let deviceID = UUID()
        let original = CheckpointSyncCodec.definitionPayload(
            gate: .morning,
            prompts: [ReflectionPrompt(text: "Focus?", kind: .text)]
        )
        let recordID = try XCTUnwrap(UUID(uuidString: original.id))
        let sealed = try AccountRecordCrypto().seal(
            original,
            namespace: .checkpoints,
            recordID: recordID,
            version: 1,
            writerCounter: 1,
            writerDeviceID: deviceID,
            keyEpoch: 1,
            updatedAt: Date(timeIntervalSince1970: 1_764_500_000),
            keys: keys
        )
        let tampered = sealed.replacing(ciphertext: "AAAA")
        XCTAssertThrowsError(
            try AccountRecordCrypto().openPlaintext(
                tampered,
                accountRootKey: keys.accountRootKey,
                signingPublicKey: keys.signingPublicKey
            )
        )
    }
}
