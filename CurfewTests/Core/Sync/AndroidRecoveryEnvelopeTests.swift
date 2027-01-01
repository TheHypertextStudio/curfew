@testable import Curfew
import CurfewProtocols
import Foundation
import Testing

/// The envelopes come from Curfew for Android's own `createRecoveryEnvelope`,
/// with a fixed test key, so these tests fail when the two apps disagree.
struct AndroidRecoveryEnvelopeTests {
    private let recoveryKey = "ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8"
    private let rootKey = Data(0 ..< 32)

    /// Android writes 0, 3, 6 or 9 fractional digits, depending on the moment.
    private let ciphertexts = [
        "2026-12-23T04:26:40Z":
            "8pbajC9_s1JmEj_9W4Dp_p_dNNS6PgHkSISTxD9Sh_kGtTZ_3sQ5EqvjZIVyOqSx",
        "2026-12-23T04:26:40.123Z":
            "8pbajC9_s1JmEj_9W4Dp_p_dNNS6PgHkSISTxD9Sh_nw1p13MjSsb6emTO1AfHM6",
        "2026-12-23T04:26:40.123456Z":
            "8pbajC9_s1JmEj_9W4Dp_p_dNNS6PgHkSISTxD9Sh_lJ44HkHpSY3LYLc1zhkGTz",
        "2026-12-23T04:26:40.123456789Z":
            "8pbajC9_s1JmEj_9W4Dp_p_dNNS6PgHkSISTxD9Sh_kH_7YET_-NTLAOXZsaALtz"
    ]

    @Test("A recovery key made on Android opens the account on this Mac")
    func opensAndroidEnvelopesWithAnyTimePrecision() throws {
        for (createdAt, ciphertext) in ciphertexts {
            let local = try AccountRecoveryEnvelopeBridge.local(
                envelope(createdAt: createdAt, ciphertext: ciphertext)
            )

            let opened = try AccountRecoveryCrypto.unwrap(local, recoveryKey: recoveryKey)
            #expect(opened == rootKey, "\(createdAt)")
        }
    }

    @Test("An envelope from Android is sent on with its original time")
    func sendsAnAndroidEnvelopeOnWithItsOriginalTime() throws {
        for (createdAt, ciphertext) in ciphertexts {
            let original = envelope(createdAt: createdAt, ciphertext: ciphertext)
            let sent = try AccountRecoveryEnvelopeBridge.generated(
                AccountRecoveryEnvelopeBridge.local(original)
            )

            #expect(sent.createdAt == createdAt)
            #expect(sent.ciphertext == ciphertext)
        }
    }

    @Test("An envelope whose time was changed does not open")
    func rejectsAnEnvelopeWhoseTimeWasChanged() throws {
        let ciphertext = try #require(ciphertexts["2026-12-23T04:26:40.123456Z"])
        let local = try AccountRecoveryEnvelopeBridge.local(
            envelope(createdAt: "2026-12-23T04:26:40.123Z", ciphertext: ciphertext)
        )

        #expect(throws: (any Error).self) {
            try AccountRecoveryCrypto.unwrap(local, recoveryKey: recoveryKey)
        }
    }

    private func envelope(createdAt: String, ciphertext: String) -> RecoveryKeyEnvelope {
        RecoveryKeyEnvelope(
            aead: .aes256Gcm,
            ciphertext: ciphertext,
            createdAt: createdAt,
            info: .curfewRecoveryWrapV2,
            kdf: .hkdfSha256,
            keyEpoch: 1,
            nonce: "UFFSU1RVVldYWVpb",
            salt: "QEFCQ0RFRkdISUpLTE1OTw"
        )
    }
}
