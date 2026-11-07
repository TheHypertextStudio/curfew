import Foundation

/// Canonicalizes IEEE P1363 P-256 signatures for encrypted records.
public enum ES256Signature {
    public enum SignatureError: Error { case invalid }
    private static let order: [UInt8] = [
        0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00,
        0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84,
        0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51
    ]
    private static let halfOrder: [UInt8] = [
        0x7F, 0xFF, 0xFF, 0xFF, 0x80, 0x00, 0x00, 0x00,
        0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xDE, 0x73, 0x7D, 0x56, 0xD3, 0x8B, 0xCF, 0x42,
        0x79, 0xDC, 0xE5, 0x61, 0x7E, 0x31, 0x92, 0xA8
    ]

    public static func lowS(_ signature: Data) throws -> Data {
        guard signature.count == 64 else { throw SignatureError.invalid }
        let bytes = [UInt8](signature)
        let r = Array(bytes[..<32])
        let s = Array(bytes[32...])
        guard r.contains(where: { $0 != 0 }), s.contains(where: { $0 != 0 }),
              r.lexicographicallyPrecedes(order), s.lexicographicallyPrecedes(order)
        else { throw SignatureError.invalid }
        guard halfOrder.lexicographicallyPrecedes(s) else { return signature }
        var normalized = [UInt8](repeating: 0, count: 32)
        var borrow = 0
        for index in (0 ..< 32).reversed() {
            let difference = Int(order[index]) - Int(s[index]) - borrow
            normalized[index] = UInt8(difference < 0 ? difference + 256 : difference)
            borrow = difference < 0 ? 1 : 0
        }
        return Data(r + normalized)
    }
}
