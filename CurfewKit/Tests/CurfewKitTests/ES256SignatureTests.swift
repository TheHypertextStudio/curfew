import CryptoKit
@testable import CurfewKit
import Foundation
import Testing

@Suite("ES256 record signature")
struct ES256SignatureTests {
    @Test("Normalize high-S signatures without changing what the key verifies")
    func normalizes() throws {
        let key = P256.Signing.PrivateKey()
        let message = Data("commitment record".utf8)
        let signature = try key.signature(for: message).rawRepresentation
        let low = try ES256Signature.lowS(signature)
        #expect(low.count == 64)
        #expect(low.prefix(32) == signature.prefix(32))
        #expect(try key.publicKey.isValidSignature(
            P256.Signing.ECDSASignature(rawRepresentation: low),
            for: message
        ))
        #expect(try ES256Signature.lowS(low) == low)
        let high = Data(repeating: 0, count: 31) + Data([1]) + Data([
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0x00,
            0x00,
            0x00,
            0x00,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xFF,
            0xBC,
            0xE6,
            0xFA,
            0xAD,
            0xA7,
            0x17,
            0x9E,
            0x84,
            0xF3,
            0xB9,
            0xCA,
            0xC2,
            0xFC,
            0x63,
            0x25,
            0x50
        ])
        let normalized = try ES256Signature.lowS(high)
        #expect(normalized.suffix(32) == Data(repeating: 0, count: 31) + Data([1]))
        #expect(throws: ES256Signature.SignatureError.invalid) {
            try ES256Signature.lowS(Data(count: 63))
        }
    }
}
