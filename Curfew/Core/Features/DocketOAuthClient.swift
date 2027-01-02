import AppKit
import AuthenticationServices
import CryptoKit
import CurfewKit
import Foundation

enum DocketClientError: Error, Equatable {
    case invalidOAuthRequest
    case invalidResponse
    case unauthorized
    case unavailable
    case staleSession
}

nonisolated struct DocketOAuthAuthorizationRequest: Equatable, Sendable {
    let authorizationURL: URL
    let clientID: String
    let redirectURI: String
    let state: String
    let verifier: String

    static func callbackScheme(for flavor: CurfewFlavor) -> String {
        flavor == .development
            ? "studio.hypertext.curfew.studio.dev"
            : "studio.hypertext.curfew"
    }

    static func create(
        clientID: String,
        state: String,
        verifier: String,
        endpoints: DocketServiceEndpoints = .current,
        flavor: CurfewFlavor = .current,
        purpose: DocketCredentialPurpose = .browserPolicy
    ) throws -> DocketOAuthAuthorizationRequest {
        guard !clientID.isEmpty, !state.isEmpty, (43 ... 128).contains(verifier.count) else {
            throw DocketClientError.invalidOAuthRequest
        }
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let redirectURI = "\(callbackScheme(for: flavor))://docket-oauth/callback"
        var components = URLComponents(
            url: endpoints.authorizationEndpoint,
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: purpose.scopes.joined(separator: " ")),
            .init(name: "resource", value: endpoints.mcpResource.absoluteString),
            .init(name: "state", value: state),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256")
        ]
        guard let authorizationURL = components?.url else {
            throw DocketClientError.invalidOAuthRequest
        }
        return .init(
            authorizationURL: authorizationURL,
            clientID: clientID,
            redirectURI: redirectURI,
            state: state,
            verifier: verifier
        )
    }

    private static func base64URL(_ data: some DataProtocol) -> String {
        Data(data).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

nonisolated enum DocketOAuthCallback {
    static func authorizationCode(
        from callback: URL,
        expectedState: String,
        flavor: CurfewFlavor = .current
    ) throws -> String {
        guard callback.scheme == DocketOAuthAuthorizationRequest.callbackScheme(for: flavor),
              callback.host == "docket-oauth",
              callback.path == "/callback",
              let components = URLComponents(url: callback, resolvingAgainstBaseURL: false)
        else { throw DocketClientError.invalidResponse }
        let queryItems = components.queryItems ?? []
        let securityNames = ["state", "code", "error"]
        guard securityNames.allSatisfy({ name in
            queryItems.filter { $0.name == name }.count <= 1
        }) else { throw DocketClientError.invalidResponse }
        let state = queryItems.first { $0.name == "state" }?.value
        let code = queryItems.first { $0.name == "code" }?.value
        let error = queryItems.first { $0.name == "error" }?.value
        guard state == expectedState,
              error == nil,
              let code,
              !code.isEmpty
        else { throw DocketClientError.invalidResponse }
        return code
    }
}

@MainActor
protocol DocketOAuthAuthorizing: AnyObject {
    func connect(at date: Date) async throws -> DocketOAuthTokens
    func refresh(now: Date) async throws -> DocketOAuthTokens
}

@MainActor
final class DocketOAuthClient: NSObject, DocketOAuthAuthorizing,
    ASWebAuthenticationPresentationContextProviding {
    private let store: DocketCredentialStore
    private let session: URLSession
    private let ownsSession: Bool
    private let endpoints: DocketServiceEndpoints
    private let flavor: CurfewFlavor
    private let purpose: DocketCredentialPurpose
    private var browserSession: ASWebAuthenticationSession?

    init(
        store: DocketCredentialStore? = nil,
        session: URLSession? = nil,
        endpoints: DocketServiceEndpoints = .current,
        flavor: CurfewFlavor = .current,
        purpose: DocketCredentialPurpose = .browserPolicy
    ) {
        precondition(store == nil || store?.purpose == purpose)
        self.store = store ?? DocketCredentialStore(endpoints: endpoints, purpose: purpose)
        self.ownsSession = session == nil
        self.session = session ?? URLSession(configuration: .ephemeral)
        self.endpoints = endpoints
        self.flavor = flavor
        self.purpose = purpose
        super.init()
    }

    deinit {
        if ownsSession {
            session.invalidateAndCancel()
        }
    }

    func connect(at date: Date) async throws -> DocketOAuthTokens {
        let request = try await makeAuthorizationRequest(
            state: Self.randomURLSafe(byteCount: 32),
            verifier: Self.randomURLSafe(byteCount: 64)
        )
        let callback = try await authenticate(request)
        let code = try DocketOAuthCallback.authorizationCode(
            from: callback,
            expectedState: request.state,
            flavor: flavor
        )
        return try await exchange(code: code, request: request, now: date)
    }

    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? NSWindow()
    }

    func exchange(
        code: String,
        request: DocketOAuthAuthorizationRequest,
        now: Date
    ) async throws -> DocketOAuthTokens {
        try await requestTokens(fields: [
            "grant_type": "authorization_code",
            "client_id": request.clientID,
            "code": code,
            "code_verifier": request.verifier,
            "redirect_uri": request.redirectURI,
            "resource": endpoints.mcpResource.absoluteString
        ], now: now)
    }

    func refresh(now: Date) async throws -> DocketOAuthTokens {
        guard let clientID = try store.loadClientID(),
              let refreshToken = try store.loadRefreshToken()
        else {
            throw DocketClientError.unauthorized
        }
        return try await requestTokens(fields: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
            "resource": endpoints.mcpResource.absoluteString
        ], now: now)
    }

    func registerClientIfNeeded() async throws -> String {
        if let clientID = try store.loadClientID(), !clientID.isEmpty {
            return clientID
        }
        var request = URLRequest(url: endpoints.registrationEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_name": "Curfew for macOS",
            "redirect_uris": [
                "\(DocketOAuthAuthorizationRequest.callbackScheme(for: flavor))://docket-oauth/callback"
            ],
            "token_endpoint_auth_method": "none",
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "scope": purpose.scopes.joined(separator: " ")
        ])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200 ..< 300).contains(http.statusCode),
              data.count <= Self.maximumOAuthResponseBytes,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let clientID = object["client_id"] as? String,
              !clientID.isEmpty
        else { throw DocketClientError.invalidResponse }
        try store.saveClientID(clientID)
        return clientID
    }

    func makeAuthorizationRequest(state: String, verifier: String) async throws
        -> DocketOAuthAuthorizationRequest {
        let clientID = try await registerClientIfNeeded()
        return try DocketOAuthAuthorizationRequest.create(
            clientID: clientID,
            state: state,
            verifier: verifier,
            endpoints: endpoints,
            flavor: flavor,
            purpose: purpose
        )
    }

    private func requestTokens(fields: [String: String], now: Date) async throws
        -> DocketOAuthTokens {
        var request = URLRequest(url: endpoints.tokenEndpoint)
        request.httpMethod = "POST"
        request.httpBody = Self.formBody(fields)
        request.setValue(
            "application/x-www-form-urlencoded; charset=UTF-8",
            forHTTPHeaderField: "Content-Type"
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200 ..< 300).contains(http.statusCode),
              data.count <= Self.maximumOAuthResponseBytes
        else { throw DocketClientError.invalidResponse }
        let wire = try JSONDecoder().decode(DocketTokenResponse.self, from: data)
        guard wire.tokenType.caseInsensitiveCompare("Bearer") == .orderedSame,
              !wire.accessToken.isEmpty,
              !wire.refreshToken.isEmpty,
              wire.expiresIn > 0
        else { throw DocketClientError.invalidResponse }
        let tokens = DocketOAuthTokens(
            accessToken: wire.accessToken,
            refreshToken: wire.refreshToken,
            expiresAt: now.addingTimeInterval(TimeInterval(wire.expiresIn))
        )
        try store.save(tokens)
        return tokens
    }

    private func authenticate(_ request: DocketOAuthAuthorizationRequest) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let browserSession = ASWebAuthenticationSession(
                url: request.authorizationURL,
                callback: .customScheme(DocketOAuthAuthorizationRequest.callbackScheme(for: flavor))
            ) { [weak self] callback, error in
                self?.browserSession = nil
                if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: error ?? DocketClientError.unauthorized)
                }
            }
            browserSession.presentationContextProvider = self
            browserSession.prefersEphemeralWebBrowserSession = true
            self.browserSession = browserSession
            guard browserSession.start() else {
                self.browserSession = nil
                continuation.resume(throwing: DocketClientError.unauthorized)
                return
            }
        }
    }

    private static func formBody(_ fields: [String: String]) -> Data {
        let value = fields.sorted { $0.key < $1.key }.map { key, value in
            "\(formEncode(key))=\(formEncode(value))"
        }.joined(separator: "&")
        return Data(value.utf8)
    }

    private static func formEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    private static func randomURLSafe(byteCount: Int) -> String {
        var data = Data(count: byteCount)
        data.withUnsafeMutableBytes { buffer in
            _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, buffer.baseAddress!)
        }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static let maximumOAuthResponseBytes = 32 * 1024
}

private nonisolated struct DocketTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let tokenType: String
    let expiresIn: Int

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
    }
}
