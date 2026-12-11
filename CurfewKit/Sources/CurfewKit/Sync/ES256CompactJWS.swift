import CryptoKit
import Foundation

/// The ES256 compact JWS checks shared by the remote-command verifier and the
/// result-receipt verifier. Each caller maps a failure onto its own error type,
/// so both keep reporting the same error for the same defect.
enum ES256CompactJWS {
    enum Failure: Error, Equatable {
        case malformedJWS
        case invalidHeader
        case unknownKey
        case invalidKey
        case invalidSignature
    }

    /// Returns the verified payload bytes of `compactJWS`, or the first check
    /// it fails in the order malformed, header, key lookup, then signature.
    static func verifiedPayload(
        _ compactJWS: String,
        expectedType: String,
        jwks: RemoteCommandJWKS
    ) -> Result<Data, Failure> {
        let segments = compactJWS.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3,
              let headerData = Base64URL.decode(String(segments[0])),
              let payloadData = Base64URL.decode(String(segments[1])),
              let signatureData = Base64URL.decode(String(segments[2])),
              signatureData.count == 64
        else {
            return .failure(.malformedJWS)
        }
        guard let header = try? JSONDecoder().decode(JWSHeader.self, from: headerData),
              header.algorithm == "ES256",
              header.type == expectedType,
              !header.keyID.isEmpty,
              header.keyID.count <= 80
        else {
            return .failure(.invalidHeader)
        }
        let matchingKeys = jwks.keys.filter { $0.keyID == header.keyID }
        guard !matchingKeys.isEmpty else {
            return .failure(.unknownKey)
        }
        guard matchingKeys.count == 1, let publicKey = matchingKeys[0].signingPublicKey else {
            return .failure(.invalidKey)
        }
        guard let signature = try? P256.Signing.ECDSASignature(rawRepresentation: signatureData),
              publicKey.isValidSignature(signature, for: Data("\(segments[0]).\(segments[1])".utf8))
        else {
            return .failure(.invalidSignature)
        }
        return .success(payloadData)
    }
}

private struct JWSHeader: Decodable {
    let algorithm: String
    let keyID: String
    let type: String

    private enum CodingKeys: String, CodingKey {
        case algorithm = "alg"
        case keyID = "kid"
        case type = "typ"
    }
}
