import CryptoKit
import CurfewKit
import CurfewProtocols
import Foundation
import Security

// The account cryptography contract keeps its wire models and primitives in one
// review unit so a protocol change cannot update one without the other.
// swiftlint:disable file_length

struct AccountPublicKeyJWK: Codable, Equatable, Sendable {
    let kty = "EC"
    let crv = "P-256"
    // JWK requires these exact one-character member names on the wire.
    // swiftlint:disable identifier_name
    let x: String
    let y: String

    private enum CodingKeys: String, CodingKey { case kty, crv, x, y }
    // swiftlint:enable identifier_name

    init(xCoordinate: String, yCoordinate: String) {
        self.x = xCoordinate
        self.y = yCoordinate
    }

    init(publicKey: P256.Signing.PublicKey) {
        let point = publicKey.x963Representation
        self.x = Self.base64URL(point[1 ..< 33])
        self.y = Self.base64URL(point[33 ..< 65])
    }

    init(agreementPublicKey: P256.KeyAgreement.PublicKey) {
        let point = agreementPublicKey.x963Representation
        self.x = Self.base64URL(point[1 ..< 33])
        self.y = Self.base64URL(point[33 ..< 65])
    }

    var signingPublicKey: P256.Signing.PublicKey? {
        try? P256.Signing.PublicKey(x963Representation: x963)
    }

    private var x963: Data {
        var result = Data([0x04])
        result.append(Self.decodeBase64URL(x) ?? Data())
        result.append(Self.decodeBase64URL(y) ?? Data())
        return result
    }

    fileprivate static func base64URL(_ data: some DataProtocol) -> String {
        Data(data).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    fileprivate static func decodeBase64URL(_ value: String) -> Data? {
        var base64 = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

struct AccountRecoveryEnvelope: Codable, Equatable, Sendable {
    let keyEpoch: Int
    let kdf: String
    let aead: String
    let info: String
    let salt: String
    let nonce: String
    let ciphertext: String
    /// The writer's exact text. It is part of the authenticated data, and
    /// Android writes up to nine fractional digits that a `Date` cannot keep.
    let createdAt: String
}

struct AccountEnrollmentBootstrap: Equatable, Sendable {
    let recoveryKey: String
    let recoveryEnvelope: AccountRecoveryEnvelope
    let encryptionPublicKey: AccountPublicKeyJWK
    let signingPublicKey: AccountPublicKeyJWK
}

struct AccountDeviceKeyMaterial: Codable, Equatable, Sendable {
    let accountRootKey: Data
    let signingPrivateKey: Data
    let encryptionPrivateKey: Data

    var signingPublicKey: AccountPublicKeyJWK {
        guard let privateKey = try? P256.Signing.PrivateKey(
            rawRepresentation: signingPrivateKey
        ) else {
            preconditionFailure("Stored account signing key is invalid")
        }
        return AccountPublicKeyJWK(publicKey: privateKey.publicKey)
    }

    var encryptionPublicKey: AccountPublicKeyJWK {
        guard let privateKey = try? P256.KeyAgreement.PrivateKey(
            rawRepresentation: encryptionPrivateKey
        ) else {
            preconditionFailure("Stored account encryption key is invalid")
        }
        return AccountPublicKeyJWK(agreementPublicKey: privateKey.publicKey)
    }
}

final class AccountDeviceKeyStore {
    private let secretStore: any AccountSecretStoring

    init(secretStore: any AccountSecretStoring = KeychainAccountSecretStore()) {
        self.secretStore = secretStore
    }

    func createEnrollment(
        deviceID: UUID,
        keyEpoch: Int,
        createdAt: Date
    ) throws -> AccountEnrollmentBootstrap {
        guard keyEpoch > 0 else { throw AccountEncryptionError.invalidKeyMaterial }
        let rootKey = randomData(count: 32)
        let recoveryKeyData = randomData(count: 32)
        let signing = P256.Signing.PrivateKey()
        let encryption = P256.KeyAgreement.PrivateKey()
        let material = AccountDeviceKeyMaterial(
            accountRootKey: rootKey,
            signingPrivateKey: signing.rawRepresentation,
            encryptionPrivateKey: encryption.rawRepresentation
        )
        try secretStore.save(
            JSONEncoder.curfew.encode(material),
            for: accountName(deviceID)
        )
        let recoveryKey = AccountPublicKeyJWK.base64URL(recoveryKeyData)
        return try AccountEnrollmentBootstrap(
            recoveryKey: recoveryKey,
            recoveryEnvelope: AccountRecoveryCrypto.wrap(
                rootKey,
                recoveryKey: recoveryKey,
                keyEpoch: keyEpoch,
                createdAt: createdAt
            ),
            encryptionPublicKey: AccountPublicKeyJWK(
                agreementPublicKey: encryption.publicKey
            ),
            signingPublicKey: AccountPublicKeyJWK(publicKey: signing.publicKey)
        )
    }

    func load(deviceID: UUID) throws -> AccountDeviceKeyMaterial? {
        guard let data = try secretStore.data(for: accountName(deviceID)) else { return nil }
        return try JSONDecoder.curfew.decode(AccountDeviceKeyMaterial.self, from: data)
    }

    func replaceAccountRootKey(_ rootKey: Data, deviceID: UUID) throws {
        guard rootKey.count == 32,
              let existing = try load(deviceID: deviceID)
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let recovered = AccountDeviceKeyMaterial(
            accountRootKey: rootKey,
            signingPrivateKey: existing.signingPrivateKey,
            encryptionPrivateKey: existing.encryptionPrivateKey
        )
        try secretStore.save(
            JSONEncoder.curfew.encode(recovered),
            for: accountName(deviceID)
        )
    }

    private func accountName(_ deviceID: UUID) -> String {
        "device-\(deviceID.uuidString.lowercased())"
    }
}

enum AccountRecoveryCrypto {
    static func wrap(
        _ accountRootKey: Data,
        recoveryKey: String,
        keyEpoch: Int,
        createdAt: Date
    ) throws -> AccountRecoveryEnvelope {
        guard accountRootKey.count == 32,
              let recovery = AccountPublicKeyJWK.decodeBase64URL(recoveryKey),
              recovery.count == 32
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let salt = randomData(count: 16)
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: recovery),
            salt: salt,
            info: Data("curfew-recovery-wrap-v2".utf8),
            outputByteCount: 32
        )
        let nonce = AES.GCM.Nonce()
        let createdAt = wireDate(createdAt)
        let aad = try canonicalJSON(["createdAt": createdAt, "keyEpoch": keyEpoch])
        let sealed = try AES.GCM.seal(accountRootKey, using: key, nonce: nonce, authenticating: aad)
        return AccountRecoveryEnvelope(
            keyEpoch: keyEpoch,
            kdf: "HKDF-SHA256",
            aead: "AES-256-GCM",
            info: "curfew-recovery-wrap-v2",
            salt: AccountPublicKeyJWK.base64URL(salt),
            nonce: AccountPublicKeyJWK.base64URL(Data(nonce)),
            ciphertext: AccountPublicKeyJWK.base64URL(sealed.ciphertext + sealed.tag),
            createdAt: createdAt
        )
    }

    static func unwrap(
        _ envelope: AccountRecoveryEnvelope,
        recoveryKey: String
    ) throws -> Data {
        guard envelope.kdf == "HKDF-SHA256",
              envelope.aead == "AES-256-GCM",
              envelope.info == "curfew-recovery-wrap-v2",
              let recovery = AccountPublicKeyJWK.decodeBase64URL(recoveryKey),
              let salt = AccountPublicKeyJWK.decodeBase64URL(envelope.salt),
              let nonceData = AccountPublicKeyJWK.decodeBase64URL(envelope.nonce),
              let combined = AccountPublicKeyJWK.decodeBase64URL(envelope.ciphertext),
              recovery.count == 32,
              salt.count == 16,
              nonceData.count == 12,
              combined.count == 48
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: recovery),
            salt: salt,
            info: Data(envelope.info.utf8),
            outputByteCount: 32
        )
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(
            nonce: nonce,
            ciphertext: combined.dropLast(16),
            tag: combined.suffix(16)
        )
        let aad = try canonicalJSON([
            "createdAt": envelope.createdAt,
            "keyEpoch": envelope.keyEpoch
        ])
        return try AES.GCM.open(box, using: key, authenticating: aad)
    }
}

enum AccountRecoveryEnvelopeBridge {
    static func generated(_ envelope: AccountRecoveryEnvelope) -> RecoveryKeyEnvelope {
        RecoveryKeyEnvelope(
            aead: .aes256Gcm,
            ciphertext: envelope.ciphertext,
            createdAt: envelope.createdAt,
            info: .curfewRecoveryWrapV2,
            kdf: .hkdfSha256,
            keyEpoch: envelope.keyEpoch,
            nonce: envelope.nonce,
            salt: envelope.salt
        )
    }

    static func local(_ envelope: RecoveryKeyEnvelope) throws -> AccountRecoveryEnvelope {
        guard envelope.aead == .aes256Gcm,
              envelope.info == .curfewRecoveryWrapV2,
              envelope.kdf == .hkdfSha256
        else { throw AccountEncryptionError.invalidKeyMaterial }
        return AccountRecoveryEnvelope(
            keyEpoch: envelope.keyEpoch,
            kdf: envelope.kdf.rawValue,
            aead: envelope.aead.rawValue,
            info: envelope.info.rawValue,
            salt: envelope.salt,
            nonce: envelope.nonce,
            ciphertext: envelope.ciphertext,
            createdAt: envelope.createdAt
        )
    }
}

enum AccountEncryptedRecordNamespace: String, Codable, Sendable {
    case accountSettings = "account_settings"
    case policy
    case wakePolicy = "wake_policy"
    case callbacks
    case campaigns
    case checkpoints
    case checkpointEntries = "checkpoint_entries"
    case unlocks
}

struct AccountEncryptedRecord: Codable, Equatable, Sendable {
    let namespace: AccountEncryptedRecordNamespace
    let recordID: UUID
    let version: Int
    let writerDeviceID: UUID
    let writerCounter: Int
    let keyEpoch: Int
    let cipherSuite: String
    let nonce: String
    let aadDigest: String
    let ciphertext: String
    let signatureAlgorithm: String
    let signature: String
    let updatedAt: Date
    var signedUpdatedAt: String?

    private enum CodingKeys: String, CodingKey {
        case namespace, version, writerCounter, keyEpoch, cipherSuite, nonce
        case aadDigest, ciphertext, signatureAlgorithm, signature, updatedAt
        case recordID = "recordId"
        case writerDeviceID = "writerDeviceId"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(namespace, forKey: .namespace)
        try container.encode(recordID.uuidString.lowercased(), forKey: .recordID)
        try container.encode(version, forKey: .version)
        try container.encode(writerDeviceID.uuidString.lowercased(), forKey: .writerDeviceID)
        try container.encode(writerCounter, forKey: .writerCounter)
        try container.encode(keyEpoch, forKey: .keyEpoch)
        try container.encode(cipherSuite, forKey: .cipherSuite)
        try container.encode(nonce, forKey: .nonce)
        try container.encode(aadDigest, forKey: .aadDigest)
        try container.encode(ciphertext, forKey: .ciphertext)
        try container.encode(signatureAlgorithm, forKey: .signatureAlgorithm)
        try container.encode(signature, forKey: .signature)
        try container.encode(signedUpdatedAt ?? wireDate(updatedAt), forKey: .updatedAt)
    }

    static func fromWire(_ wire: CurfewProtocols.EncryptedRecord) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = ISO8601DateFormatter.curfewFractional.date(from: text)
                ?? ISO8601DateFormatter.curfew.date(from: text)
            else { throw AccountEncryptionError.invalidKeyMaterial }
            return date
        }
        var record = try decoder.decode(Self.self, from: wire.jsonData())
        record.signedUpdatedAt = wire.updatedAt
        return record
    }

    func replacing(ciphertext: String) -> AccountEncryptedRecord {
        AccountEncryptedRecord(
            namespace: namespace,
            recordID: recordID,
            version: version,
            writerDeviceID: writerDeviceID,
            writerCounter: writerCounter,
            keyEpoch: keyEpoch,
            cipherSuite: cipherSuite,
            nonce: nonce,
            aadDigest: aadDigest,
            ciphertext: ciphertext,
            signatureAlgorithm: signatureAlgorithm,
            signature: signature,
            updatedAt: updatedAt,
            signedUpdatedAt: signedUpdatedAt
        )
    }
}

struct AccountRecordCrypto {
    func verifySignature(
        _ record: AccountEncryptedRecord,
        signingPublicKey: AccountPublicKeyJWK
    ) throws {
        guard record.cipherSuite == "AES-256-GCM",
              record.signatureAlgorithm == "ES256-P1363-SHA256",
              let publicKey = signingPublicKey.signingPublicKey,
              let signatureData = AccountPublicKeyJWK.decodeBase64URL(record.signature),
              signatureData.count == 64
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: signatureData)
        guard try publicKey.isValidSignature(signature, for: signatureInput(record)) else {
            throw AccountEncryptionError.authenticationFailed
        }
    }

    // These fields form the signed record header. Keeping them explicit at the
    // call site prevents a caller from signing a header it did not construct.
    // swiftlint:disable:next function_parameter_count function_body_length
    func seal(
        _ value: some Encodable,
        namespace: AccountEncryptedRecordNamespace,
        recordID: UUID,
        version: Int,
        writerCounter: Int,
        writerDeviceID: UUID,
        keyEpoch: Int,
        updatedAt: Date,
        keys: AccountDeviceKeyMaterial
    ) throws -> AccountEncryptedRecord {
        guard keys.accountRootKey.count == 32,
              version > 0, writerCounter > 0, keyEpoch > 0
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let header = headerObject(
            namespace: namespace,
            recordID: recordID,
            version: version,
            writerCounter: writerCounter,
            writerDeviceID: writerDeviceID,
            keyEpoch: keyEpoch,
            updatedAt: updatedAt
        )
        let aad = try canonicalJSON(header)
        let nonce = AES.GCM.Nonce()
        let sealed = try AES.GCM.seal(
            JSONEncoder.curfew.encode(value),
            using: namespaceKey(keys.accountRootKey, namespace, keyEpoch),
            nonce: nonce,
            authenticating: aad
        )
        let ciphertext = AccountPublicKeyJWK.base64URL(sealed.ciphertext + sealed.tag)
        let aadDigest = AccountPublicKeyJWK.base64URL(Data(SHA256.hash(data: aad)))
        let unsigned = AccountEncryptedRecord(
            namespace: namespace,
            recordID: recordID,
            version: version,
            writerDeviceID: writerDeviceID,
            writerCounter: writerCounter,
            keyEpoch: keyEpoch,
            cipherSuite: "AES-256-GCM",
            nonce: AccountPublicKeyJWK.base64URL(Data(nonce)),
            aadDigest: aadDigest,
            ciphertext: ciphertext,
            signatureAlgorithm: "ES256-P1363-SHA256",
            signature: "",
            updatedAt: updatedAt
        )
        let signingKey = try P256.Signing.PrivateKey(rawRepresentation: keys.signingPrivateKey)
        let signature = try canonicalP256Signature(
            signingKey.signature(for: signatureInput(unsigned)).rawRepresentation
        )
        return AccountEncryptedRecord(
            namespace: unsigned.namespace,
            recordID: unsigned.recordID,
            version: unsigned.version,
            writerDeviceID: unsigned.writerDeviceID,
            writerCounter: unsigned.writerCounter,
            keyEpoch: unsigned.keyEpoch,
            cipherSuite: unsigned.cipherSuite,
            nonce: unsigned.nonce,
            aadDigest: unsigned.aadDigest,
            ciphertext: unsigned.ciphertext,
            signatureAlgorithm: unsigned.signatureAlgorithm,
            signature: AccountPublicKeyJWK.base64URL(signature),
            updatedAt: unsigned.updatedAt
        )
    }

    func open<Value: Decodable>(
        _ record: AccountEncryptedRecord,
        as type: Value.Type,
        accountRootKey: Data,
        signingPublicKey: AccountPublicKeyJWK
    ) throws -> Value {
        try JSONDecoder.curfew.decode(type, from: openPlaintext(
            record, accountRootKey: accountRootKey, signingPublicKey: signingPublicKey
        ))
    }

    /// Verifies and decrypts a record without decoding it, for readers that
    /// must inspect the exact JSON before trusting it.
    func openPlaintext(
        _ record: AccountEncryptedRecord,
        accountRootKey: Data,
        signingPublicKey: AccountPublicKeyJWK
    ) throws -> Data {
        guard record.cipherSuite == "AES-256-GCM",
              record.signatureAlgorithm == "ES256-P1363-SHA256",
              let publicKey = signingPublicKey.signingPublicKey,
              let signatureData = AccountPublicKeyJWK.decodeBase64URL(record.signature),
              let nonceData = AccountPublicKeyJWK.decodeBase64URL(record.nonce),
              let combined = AccountPublicKeyJWK.decodeBase64URL(record.ciphertext),
              signatureData.count == 64,
              nonceData.count == 12,
              combined.count >= 16
        else { throw AccountEncryptionError.invalidKeyMaterial }
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: signatureData)
        guard try publicKey.isValidSignature(signature, for: signatureInput(record)) else {
            throw AccountEncryptionError.authenticationFailed
        }
        let aad = try canonicalJSON(headerObject(
            namespace: record.namespace,
            recordID: record.recordID,
            version: record.version,
            writerCounter: record.writerCounter,
            writerDeviceID: record.writerDeviceID,
            keyEpoch: record.keyEpoch,
            updatedAt: record.updatedAt,
            signedUpdatedAt: record.signedUpdatedAt
        ))
        guard AccountPublicKeyJWK.base64URL(Data(SHA256.hash(data: aad))) == record.aadDigest else {
            throw AccountEncryptionError.authenticationFailed
        }
        let box = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: nonceData),
            ciphertext: combined.dropLast(16),
            tag: combined.suffix(16)
        )
        return try AES.GCM.open(
            box,
            using: namespaceKey(accountRootKey, record.namespace, record.keyEpoch),
            authenticating: aad
        )
    }

    private func signatureInput(_ record: AccountEncryptedRecord) throws -> Data {
        try canonicalJSON([
            "aadDigest": record.aadDigest,
            "cipherSuite": record.cipherSuite,
            "ciphertext": record.ciphertext,
            "keyEpoch": record.keyEpoch,
            "namespace": record.namespace.rawValue,
            "nonce": record.nonce,
            "recordId": record.recordID.uuidString.lowercased(),
            "signatureAlgorithm": record.signatureAlgorithm,
            "updatedAt": record.signedUpdatedAt ?? wireDate(record.updatedAt),
            "version": record.version,
            "writerCounter": record.writerCounter,
            "writerDeviceId": record.writerDeviceID.uuidString.lowercased()
        ])
    }
}

private func canonicalP256Signature(_ signature: Data) -> Data {
    let order: [UInt8] = [
        0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00,
        0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84,
        0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51
    ]
    let halfOrder: [UInt8] = [
        0x7F, 0xFF, 0xFF, 0xFF, 0x80, 0x00, 0x00, 0x00,
        0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xDE, 0x73, 0x7D, 0x56, 0xD3, 0x8B, 0xCF, 0x42,
        0x79, 0xDC, 0xE5, 0x61, 0x7E, 0x31, 0x92, 0xA8
    ]
    let value = Array(signature.suffix(32))
    guard halfOrder.lexicographicallyPrecedes(value) else { return signature }
    var normalized = [UInt8](repeating: 0, count: 32)
    var borrow = 0
    for index in (0 ..< 32).reversed() {
        let difference = Int(order[index]) - Int(value[index]) - borrow
        normalized[index] = UInt8(difference < 0 ? difference + 256 : difference)
        borrow = difference < 0 ? 1 : 0
    }
    return Data(signature.prefix(32)) + Data(normalized)
}

private func namespaceKey(
    _ accountRootKey: Data,
    _ namespace: AccountEncryptedRecordNamespace,
    _ keyEpoch: Int
) -> SymmetricKey {
    HKDF<SHA256>.deriveKey(
        inputKeyMaterial: SymmetricKey(data: accountRootKey),
        salt: Data("curfew-encrypted-record-v2".utf8),
        info: Data("namespace=\(namespace.rawValue);keyEpoch=\(keyEpoch)".utf8),
        outputByteCount: 32
    )
}

// These fields must match `seal` because this object is authenticated data.
// swiftlint:disable:next function_parameter_count
private func headerObject(
    namespace: AccountEncryptedRecordNamespace,
    recordID: UUID,
    version: Int,
    writerCounter: Int,
    writerDeviceID: UUID,
    keyEpoch: Int,
    updatedAt: Date,
    signedUpdatedAt: String? = nil
) -> [String: Any] {
    [
        "cipherSuite": "AES-256-GCM",
        "keyEpoch": keyEpoch,
        "namespace": namespace.rawValue,
        "recordId": recordID.uuidString.lowercased(),
        "updatedAt": signedUpdatedAt ?? wireDate(updatedAt),
        "version": version,
        "writerCounter": writerCounter,
        "writerDeviceId": writerDeviceID.uuidString.lowercased()
    ]
}

private func canonicalJSON(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(
        withJSONObject: object,
        options: [.sortedKeys, .withoutEscapingSlashes]
    )
}

extension AccountEncryptedRecord {
    func policyWireRecord() throws -> CurfewProtocols.EncryptedRecord {
        guard namespace == .policy else {
            throw AccountEncryptionError.invalidKeyMaterial
        }
        return try wireRecord()
    }

    func wireRecord() throws -> CurfewProtocols.EncryptedRecord {
        guard cipherSuite == "AES-256-GCM",
              signatureAlgorithm == "ES256-P1363-SHA256" else {
            throw AccountEncryptionError.invalidKeyMaterial
        }
        let wireNamespace: CurfewProtocols.EncryptedRecordNamespace = switch namespace {
        case .accountSettings: .accountSettings
        case .policy: .policy
        case .callbacks: .callbacks
        case .campaigns: .campaigns
        case .checkpoints: .checkpoints
        case .checkpointEntries: .checkpointEntries
        case .unlocks: .unlocks
        case .wakePolicy: throw AccountEncryptionError.invalidKeyMaterial
        }
        return CurfewProtocols.EncryptedRecord(
            aadDigest: aadDigest, cipherSuite: .aes256Gcm, ciphertext: ciphertext,
            keyEpoch: keyEpoch, namespace: wireNamespace, nonce: nonce,
            recordID: recordID.uuidString.lowercased(), signature: signature,
            signatureAlgorithm: .es256P1363Sha256,
            updatedAt: signedUpdatedAt ?? wireDate(updatedAt), version: version,
            writerCounter: writerCounter, writerDeviceID: writerDeviceID.uuidString.lowercased()
        )
    }
}

private func wireDate(_ date: Date) -> String {
    let seconds = date.timeIntervalSince1970
    let formatter = seconds == seconds.rounded(.down)
        ? ISO8601DateFormatter.curfew
        : ISO8601DateFormatter.curfewFractional
    return formatter.string(from: date)
}

private func randomData(count: Int) -> Data {
    var bytes = Data(count: count)
    bytes.withUnsafeMutableBytes { pointer in
        precondition(
            SecRandomCopyBytes(kSecRandomDefault, count, pointer.baseAddress!) ==
                errSecSuccess
        )
    }
    return bytes
}

private extension JSONEncoder {
    static var curfew: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

private extension JSONDecoder {
    static var curfew: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension ISO8601DateFormatter {
    static let curfewFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let curfew: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}
