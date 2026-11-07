import Foundation

public nonisolated struct DocketOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date
    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

public nonisolated enum DocketCredentialPurpose: Equatable, Sendable {
    case browserPolicy
    case timeProgress

    public var scopes: [String] {
        switch self {
        case .browserPolicy: ["work:read", "agents:run", "offline_access"]
        case .timeProgress: ["time:progress", "offline_access"]
        }
    }
}

@MainActor
public final class DocketCredentialStore {
    public static let clientIDAccount = "oauth-client-id"
    public static let accessTokenAccount = "oauth-access-token"
    public static let refreshTokenAccount = "oauth-refresh-token"
    public static let expirationAccount = "oauth-expiration"

    private let secretStore: any AccountSecretStoring
    public let purpose: DocketCredentialPurpose
    private var cachedTokens: DocketOAuthTokens?
    private var hasLoadedTokens = false
    private var cachedRefreshToken: String?
    private var hasLoadedRefreshToken = false
    private var cachedClientID: String?
    private var hasLoadedClientID = false

    public init(
        secretStore: (any AccountSecretStoring)? = nil,
        endpoints: DocketServiceEndpoints = .current,
        purpose: DocketCredentialPurpose = .browserPolicy
    ) {
        self.purpose = purpose
        self.secretStore = secretStore ?? KeychainAccountSecretStore(
            service: endpoints.keychainService
        )
    }

    private func account(_ name: String) -> String {
        switch purpose {
        case .browserPolicy: name
        case .timeProgress: "time-progress-\(name)"
        }
    }

    public func load() throws -> DocketOAuthTokens? {
        if hasLoadedTokens {
            return cachedTokens
        }
        guard let accessData = try secretStore.data(for: account(Self.accessTokenAccount)),
              let accessToken = String(data: accessData, encoding: .utf8),
              let refreshToken = try loadRefreshToken(),
              let expirationData = try secretStore.data(for: account(Self.expirationAccount)),
              let expirationString = String(data: expirationData, encoding: .utf8),
              let expiration = TimeInterval(expirationString)
        else {
            hasLoadedTokens = true
            cachedTokens = nil
            return nil
        }
        let tokens = DocketOAuthTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date(timeIntervalSince1970: expiration)
        )
        cachedTokens = tokens
        hasLoadedTokens = true
        return tokens
    }

    public func loadClientID() throws -> String? {
        if hasLoadedClientID {
            return cachedClientID
        }
        let clientID = try secretStore.data(for: account(Self.clientIDAccount))
            .flatMap { String(data: $0, encoding: .utf8) }
        cachedClientID = clientID
        hasLoadedClientID = true
        return clientID
    }

    public func saveClientID(_ clientID: String) throws {
        try secretStore.save(Data(clientID.utf8), for: account(Self.clientIDAccount))
        cachedClientID = clientID
        hasLoadedClientID = true
    }

    public func loadRefreshToken() throws -> String? {
        if hasLoadedRefreshToken {
            return cachedRefreshToken
        }
        let refreshToken = try secretStore.data(for: account(Self.refreshTokenAccount))
            .flatMap { String(data: $0, encoding: .utf8) }
        cachedRefreshToken = refreshToken
        hasLoadedRefreshToken = true
        return refreshToken
    }

    public func save(_ tokens: DocketOAuthTokens) throws {
        // Save the rotating credential first. A crash cannot leave a spent
        // refresh token paired with a newer access token.
        try secretStore.save(Data(tokens.refreshToken.utf8), for: account(Self.refreshTokenAccount))
        try secretStore.save(Data(tokens.accessToken.utf8), for: account(Self.accessTokenAccount))
        try secretStore.save(
            Data(String(tokens.expiresAt.timeIntervalSince1970).utf8),
            for: account(Self.expirationAccount)
        )
        cachedRefreshToken = tokens.refreshToken
        hasLoadedRefreshToken = true
        cachedTokens = tokens
        hasLoadedTokens = true
    }

    public func clear() throws {
        cachedClientID = nil
        hasLoadedClientID = true
        cachedRefreshToken = nil
        hasLoadedRefreshToken = true
        cachedTokens = nil
        hasLoadedTokens = true
        try secretStore.delete(account(Self.clientIDAccount))
        try secretStore.delete(account(Self.accessTokenAccount))
        try secretStore.delete(account(Self.refreshTokenAccount))
        try secretStore.delete(account(Self.expirationAccount))
    }
}
