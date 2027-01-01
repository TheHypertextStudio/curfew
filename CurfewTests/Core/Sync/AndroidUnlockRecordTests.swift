@testable import Curfew
import CurfewProtocols
import Foundation
import Testing

/// Records that Curfew for Android's own sealing code wrote, with throwaway
/// keys. Both apps have tests that read what they wrote themselves, and those
/// still pass when the two disagree about the format. These do not.
struct AndroidUnlockRecordTests {
    private let accountRootKey = Data(0 ..< 32)

    @Test("A morning unlock from Android opens this Mac")
    func morningUnlock() throws {
        let release = try MorningReleaseCodec.release(
            from: record(Self.morningUnlock), peers: [phone()], accountRootKey: accountRootKey
        )
        let releasedAt = Date(timeIntervalSince1970: 1_800_000_000.25)
        #expect(release == MorningRelease(releasedAt: releasedAt, kind: .satisfied))
    }

    @Test("A reason written on Android reads the same on this Mac")
    func earlyUnlock() throws {
        let sealed = try record(Self.earlyUnlock)
        let writer = try phone()
        let plaintext = try AccountRecordCrypto().openPlaintext(
            AccountEncryptedRecord.fromWire(sealed),
            accountRootKey: accountRootKey,
            signingPublicKey: AccountPublicKeyJWK(
                xCoordinate: writer.signingPublicKeyJwk.x,
                yCoordinate: writer.signingPublicKeyJwk.y
            )
        )
        let unlock = try #require(UnlockRecordCodec.unlock(from: plaintext))
        #expect(unlock.id == UUID(uuidString: sealed.recordID))
        #expect(unlock.kind == .workBlock)
        #expect(unlock.label == "Café / \"Focus\"")
        #expect(unlock.reason == "A call came in 🌙\nfrom work")
        #expect(unlock.startsAt == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(unlock.durationMinutes == nil)
        #expect(unlock.targetDeviceIDs.map { $0.uuidString.lowercased() } == [writer.deviceID])
    }

    private func record(_ json: String) throws -> CurfewProtocols.EncryptedRecord {
        try JSONDecoder().decode(CurfewProtocols.EncryptedRecord.self, from: Data(json.utf8))
    }

    private func phone() throws -> CurfewProtocols.AccountDeviceEnrollment {
        try JSONDecoder().decode(
            CurfewProtocols.AccountDeviceEnrollment.self, from: Data(Self.phoneEnrollment.utf8)
        )
    }

    private static let phoneEnrollment = #"""
    {
        "deviceId": "dddddddd-0000-4000-8000-000000000002",
        "encryptionPublicKeyJwk": {
            "crv": "P-256",
            "kty": "EC",
            "x": "qgO3XHORKD-LX1ekKuje24kCCGslU7Zx_pQMX5lPbU4",
            "y": "RM4ybp-o_stx8cMOmHXz6n9-udufDdGt30JGzgLLwkk"
        },
        "enrolledAt": "2026-12-01T00:00:00Z",
        "keyEpoch": 3,
        "protocolVersion": "0.1",
        "signingPublicKeyJwk": {
            "crv": "P-256",
            "kty": "EC",
            "x": "qgO3XHORKD-LX1ekKuje24kCCGslU7Zx_pQMX5lPbU4",
            "y": "RM4ybp-o_stx8cMOmHXz6n9-udufDdGt30JGzgLLwkk"
        }
    }
    """#

    private static let morningUnlock = #"""
    {
        "aadDigest": "5uKmRJklV5eqBoB4AnYo3j1iUKeAMjNCvDqtZlPi_y4",
        "cipherSuite": "AES-256-GCM",
        "ciphertext": "TryTu_Ao6-8nQm4BQkrcXCymN6XeA6P4khzsdRBt1rnvgmFvgQY1Rd7qzaKf654Ak\#
    V75qt1hjx288N5V3Sbg70yKxxrSXpPurMGm05uPxayY6tO7e9zxV6PxEH8lyhzc6T_EhHktSdvmZKKgwwS36\#
    thlfNUh9Xw8c7piEuoXsgaSrZ9Q_5A38HxTb80ISTa981cTSwxPZ98wtPqm6dHWbU606kXxF__OHefe7b2sJ\#
    KbDoaqiyKE2fE-y6G7QhQ",
        "keyEpoch": 3,
        "namespace": "campaigns",
        "nonce": "MonS4ApOV30q9grO",
        "recordId": "33333333-2222-4333-8444-555555555555",
        "signature": "Gva6VhzdA66Ztj21DKO4doylCrxPJmPFUzVxS-Y0xIxwp48Qze0NGVV6uZ7yprL0gM\#
    HEcy7VAdBcpQPOVoufMw",
        "signatureAlgorithm": "ES256-P1363-SHA256",
        "updatedAt": "2027-01-15T08:00:00.250Z",
        "version": 1,
        "writerCounter": 1,
        "writerDeviceId": "dddddddd-0000-4000-8000-000000000002"
    }
    """#

    private static let earlyUnlock = #"""
    {
        "aadDigest": "5efvd5am5laYxQM2QjW7gM9pgxa5tUMNi41iaxbTABY",
        "cipherSuite": "AES-256-GCM",
        "ciphertext": "zQHcMAUcOzRulBlvFqNku6J69_KjA84TZdOKd9-YxlmHy7DkaLS4xmyqa4Q4C5fk_\#
    BnHbgY2rERtvpKXM8E_quxuM9P10jSa2E2yf4NIV_hS6zACWE9Gtv94Ictmah0V8KIiNvMzqRAWkh41Eqy-8\#
    eHVSActM-a0ilaiJqSFCjh5EfiaE16b5Yq_jfIPDcbMI9iVYkDFCd6PcRqgPg1r7zt1eFNW3if-dvP1Q4E4Q\#
    je2U20KJF5QzqlfTXIuJOYFWy5RwSBCQRDi7Tw8Gws4K26GZE82z6muPbcFWA3c6lNPI3hDdlB3R12Ympz5B\#
    8bHRbVSV4OFH7Wr1w0XmVftzRstKKNl6TZn_WHlycg7wr7_QWccVqDT1DW7dViNkw",
        "keyEpoch": 3,
        "namespace": "unlocks",
        "nonce": "NLHwbUF-I-XmMEui",
        "recordId": "44444444-2222-4333-8444-555555555555",
        "signature": "8jlsQjXBtHExAvnNVZF5PMALPNaTvk9xVQzKFvk5NDhz1HrFG1ExtBm8WMETyU5pZB\#
    Pzm0V7qXCI8Xh_Wu7M5g",
        "signatureAlgorithm": "ES256-P1363-SHA256",
        "updatedAt": "2027-01-15T08:00:00Z",
        "version": 1,
        "writerCounter": 2,
        "writerDeviceId": "dddddddd-0000-4000-8000-000000000002"
    }
    """#
}
