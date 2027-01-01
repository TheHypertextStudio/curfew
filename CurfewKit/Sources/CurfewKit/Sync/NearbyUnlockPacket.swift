import CryptoKit
import Foundation

/// One datagram Curfew devices send each other over the local network, so a
/// morning unlock opens the others while the internet is down.
///
/// Every packet has the same size and holds nothing readable: no name, account,
/// device or time. A packet with an unlock looks like one without, because
/// devices also send empty packets. `docs/nearby-unlock.md` in curfew-protocols
/// defines the format that Curfew for Android shares.
public enum NearbyUnlockPacket {
    public enum Content: Equatable, Sendable {
        /// Sent so that nobody watching can tell when someone unlocks.
        case empty
        /// A signed encrypted record, in the form the account service stores.
        case record(Data)
    }

    public enum PacketError: Error, Equatable {
        case invalidKey
        case recordTooLarge
    }

    /// Fits one unfragmented packet on any network Curfew meets.
    public static let size = 1200
    public static let maximumRecordBytes = size - nonceBytes - tagBytes - lengthBytes

    private static let label = Data("curfew-nearby-unlock-v1".utf8)
    private static let nonceBytes = 12
    private static let tagBytes = 16
    private static let lengthBytes = 2

    public static func seal(
        _ content: Content, accountRootKey: Data, nonce: Data? = nil
    ) throws -> Data {
        let record: Data = switch content {
        case .empty: Data()
        case .record(let data): data
        }
        guard record.count <= maximumRecordBytes else { throw PacketError.recordTooLarge }
        var plaintext = Data([UInt8(record.count >> 8), UInt8(record.count & 0xFF)])
        plaintext.append(record)
        plaintext.append(Data(count: lengthBytes + maximumRecordBytes - plaintext.count))
        let sealed = try AES.GCM.seal(
            plaintext, using: packetKey(accountRootKey),
            nonce: nonce.map { try AES.GCM.Nonce(data: $0) } ?? AES.GCM.Nonce(),
            authenticating: label
        )
        return Data(sealed.nonce) + sealed.ciphertext + sealed.tag
    }

    /// What `packet` says, or `nil` unless a device holding this account's key
    /// made it. That alone doesn't prove an unlock: the record inside must also
    /// carry the signature of a device that is still on the account.
    public static func open(_ packet: Data, accountRootKey: Data) -> Content? {
        guard packet.count == size,
              let key = try? packetKey(accountRootKey),
              let box = try? AES.GCM.SealedBox(combined: packet),
              let plaintext = try? AES.GCM.open(box, using: key, authenticating: label)
        else { return nil }
        let bytes = Data(plaintext)
        let count = Int(bytes[0]) << 8 | Int(bytes[1])
        guard count <= maximumRecordBytes else { return nil }
        return count == 0 ? .empty : .record(Data(bytes[lengthBytes ..< lengthBytes + count]))
    }

    private static func packetKey(_ accountRootKey: Data) throws -> SymmetricKey {
        guard accountRootKey.count == 32 else { throw PacketError.invalidKey }
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: accountRootKey),
            salt: label, info: Data("packet".utf8), outputByteCount: 32
        )
    }
}
