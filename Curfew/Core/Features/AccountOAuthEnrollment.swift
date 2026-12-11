import AppKit
import AuthenticationServices
import CryptoKit
import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

enum AccountOAuthOfficialClient {
    static let clientID = "curfew-native-client"
}

typealias AccountOAuthBrowserSessionFactory = @MainActor (
    URL,
    ASWebAuthenticationSession.Callback,
    @escaping ASWebAuthenticationSession.CompletionHandler
) -> ASWebAuthenticationSession

@MainActor
final class AccountOAuthEnrollmentService: NSObject {
    private let secretStore: any AccountSecretStoring
    private let session: URLSession
    private let ownsSession: Bool
    private let endpoints: CurfewServiceEndpoints
    private let callbackRouter: any AccountOAuthCallbackRouting
    private let browserSessionFactory: AccountOAuthBrowserSessionFactory
    private let allowsHeadlessSignIn: Bool
    private let authenticationGate = AccountOAuthAuthenticationGate()
    private let presentationContext = AccountOAuthPresentationContext()
    private var browserSession: ASWebAuthenticationSession?
    private var callbackRegistration: UUID?
    private var authenticationContinuation: CheckedContinuation<URL, any Error>?
    private var authenticationAttempt: UUID?
    private var cancellationRequested = false

    init(
        secretStore: any AccountSecretStoring = KeychainAccountSecretStore(),
        session: URLSession? = nil,
        endpoints: CurfewServiceEndpoints = .current,
        callbackRouter: (any AccountOAuthCallbackRouting)? = nil,
        allowsHeadlessSignIn: Bool = false,
        browserSessionFactory: @escaping AccountOAuthBrowserSessionFactory = {
            ASWebAuthenticationSession(url: $0, callback: $1, completionHandler: $2)
        }
    ) {
        self.secretStore = secretStore
        self.endpoints = endpoints
        self.callbackRouter = callbackRouter ?? AccountOAuthCallbackRouter.shared
        self.allowsHeadlessSignIn = allowsHeadlessSignIn
        self.browserSessionFactory = browserSessionFactory
        self.ownsSession = session == nil
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: RejectingRedirectSessionDelegate(),
            delegateQueue: nil
        )
    }

    deinit {
        if ownsSession {
            session.invalidateAndCancel()
        }
    }

    func signIn(
        presentationWindow: NSWindow?,
        authorizationURLHandler: @escaping @MainActor (URL) -> Void
    ) async throws -> AccountOAuthGrant {
        try await authorize(
            presentationWindow: presentationWindow,
            authorizationURLHandler: authorizationURLHandler,
            expectedAccountUserID: nil
        )
    }

    func reauthorize(
        expectedAccountUserID: String,
        presentationWindow: NSWindow?,
        authorizationURLHandler: @escaping @MainActor (URL) -> Void
    ) async throws -> AccountOAuthGrant {
        try await authorize(
            presentationWindow: presentationWindow,
            authorizationURLHandler: authorizationURLHandler,
            expectedAccountUserID: expectedAccountUserID
        )
    }

    private func authorize(
        presentationWindow: NSWindow?,
        authorizationURLHandler: @escaping @MainActor (URL) -> Void,
        expectedAccountUserID: String?
    ) async throws -> AccountOAuthGrant {
        try authenticationGate.begin()
        defer { authenticationGate.finish() }
        cancellationRequested = false
        try Task.checkCancellation()
        presentationContext.settingsWindow = presentationWindow
        if presentationWindow != nil || !allowsHeadlessSignIn {
            try presentationContext.prepareForPresentation()
        }
        defer { presentationContext.finishPresentation() }
        let clientID = AccountOAuthOfficialClient.clientID
        let request = try AccountOAuthEnrollmentRequest.create(
            clientID: clientID,
            state: AccountOAuthEnrollmentRequest.randomURLSafe(byteCount: 32),
            verifier: AccountOAuthEnrollmentRequest.randomURLSafe(byteCount: 64),
            endpoints: endpoints
        )
        authorizationURLHandler(request.authorizationURL)
        let callback = try await authenticate(request, headless: presentationWindow == nil)
        let code = try AccountOAuthCallback.authorizationCode(
            from: callback,
            expectedState: request.state,
            expectedRedirectURI: request.redirectURI
        )
        accountOAuthLogger.info("OAuth browser callback accepted")
        return try await completeAuthorization(
            code: code,
            clientID: clientID,
            request: request,
            expectedAccountUserID: expectedAccountUserID
        )
    }

    private func completeAuthorization(
        code: String,
        clientID: String,
        request: AccountOAuthEnrollmentRequest,
        expectedAccountUserID: String?
    ) async throws -> AccountOAuthGrant {
        do {
            let tokens: AccountOAuthTokens
            do {
                tokens = try await exchange(code: code, clientID: clientID, request: request)
            } catch {
                accountOAuthLogger.error("OAuth token exchange failed after browser callback")
                throw error
            }
            guard !cancellationRequested else { throw CancellationError() }
            try Task.checkCancellation()
            let grant = AccountOAuthGrant(
                resourceTokens: tokens,
                state: request.state,
                codeChallenge: request.codeChallenge
            )
            do {
                try await persist(grant, expectedAccountUserID: expectedAccountUserID)
            } catch {
                accountOAuthLogger.error("OAuth account verification or credential commit failed")
                throw error
            }
            accountOAuthLogger.info("OAuth grant committed")
            return grant
        } catch is CancellationError {
            throw CancellationError()
        } catch AccountOAuthEnrollmentError.accountMismatch {
            throw AccountOAuthEnrollmentError.accountMismatch
        } catch OAuthCredentialPersistenceError.storageUnavailable {
            throw OAuthCredentialPersistenceError.storageUnavailable
        } catch {
            if cancellationRequested || Task.isCancelled {
                throw CancellationError()
            }
            throw AccountOAuthEnrollmentError.browserCompletedConnectionFailed
        }
    }

    private func persist(
        _ grant: AccountOAuthGrant,
        expectedAccountUserID: String?
    ) async throws {
        if let expectedAccountUserID {
            try await AccountOAuthReauthorization.commit(
                grant: grant,
                expectedAccountUserID: expectedAccountUserID,
                secretStore: secretStore,
                session: session,
                endpoints: endpoints
            )
        } else {
            try secretStore.save(
                Data(AccountOAuthOfficialClient.clientID.utf8),
                for: "oauth-client-id"
            )
            // Persist the refresh token before its paired access token so an
            // interrupted write cannot expose an access token with no renewal path.
            try secretStore.save(Data(grant.tokens.refreshToken.utf8), for: "oauth-refresh-token")
            try secretStore.save(Data(grant.tokens.accessToken.utf8), for: "oauth-access-token")
        }
    }

    func cancelSignIn() {
        cancellationRequested = true
        finishAuthentication(with: .failure(CancellationError()))
    }
}

private extension AccountOAuthEnrollmentService {
    func authenticate(
        _ request: AccountOAuthEnrollmentRequest,
        headless: Bool
    ) async throws -> URL {
        accountOAuthLogger.info("OAuth browser session requested")
        let attempt = UUID()
        return try await withCheckedThrowingContinuation { continuation in
            authenticationAttempt = attempt
            authenticationContinuation = continuation
            do {
                callbackRegistration = try callbackRouter.register(
                    expectedState: request.state,
                    expectedRedirectURI: request.redirectURI
                ) { [weak self] callback in
                    guard self?.authenticationAttempt == attempt else { return }
                    self?.finishAuthentication(with: .success(callback))
                }
            } catch {
                finishAuthentication(with: .failure(error))
                return
            }
            if headless {
                return
            }
            let browserSession = browserSessionFactory(
                request.authorizationURL,
                AccountOAuthCallbackPolicy.callback(for: endpoints)
            ) { [weak self] callback, error in
                self?.completeBrowserAuthentication(
                    callback: callback,
                    error: error,
                    attempt: attempt
                )
            }
            browserSession.presentationContextProvider = presentationContext
            AccountOAuthBrowserPolicy.configure(browserSession)
            self.browserSession = browserSession
            guard browserSession.start() else {
                accountOAuthLogger.error("OAuth browser session refused to start")
                finishAuthentication(with: .failure(
                    AccountOAuthEnrollmentError.authorizationRejected
                ))
                return
            }
        }
    }

    func completeBrowserAuthentication(callback: URL?, error: Error?, attempt: UUID) {
        guard authenticationAttempt == attempt, authenticationContinuation != nil else { return }
        if let callback {
            finishAuthentication(with: .success(callback))
        } else {
            let failure = error as NSError?
            let failureDomain = failure?.domain ?? "none"
            let failureCode = failure?.code ?? 0
            accountOAuthLogger.error(
                "OAuth browser session failed: domain=\(failureDomain, privacy: .public) code=\(failureCode)"
            )
            finishAuthentication(with: .failure(
                error ?? AccountOAuthEnrollmentError.authorizationRejected
            ))
        }
    }

    func finishAuthentication(with result: Swift.Result<URL, any Error>) {
        guard let continuation = authenticationContinuation else { return }
        authenticationContinuation = nil
        authenticationAttempt = nil
        if let callbackRegistration {
            callbackRouter.unregister(callbackRegistration)
            self.callbackRegistration = nil
        }
        let activeSession = browserSession
        browserSession = nil
        activeSession?.cancel()
        continuation.resume(with: result)
    }

    func exchange(
        code: String,
        clientID: String,
        request: AccountOAuthEnrollmentRequest
    ) async throws -> AccountOAuthTokens {
        var tokenRequest = URLRequest(url: request.tokenURL)
        tokenRequest.httpMethod = "POST"
        tokenRequest.httpBody = AccountOAuthTokenRequest.authorizationCodeBody(
            code: code,
            clientID: clientID,
            verifier: request.verifier,
            redirectURI: request.redirectURI,
            resource: endpoints.syncResource.absoluteString
        )
        tokenRequest.setValue(
            "application/x-www-form-urlencoded; charset=UTF-8",
            forHTTPHeaderField: "Content-Type"
        )
        tokenRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await AccountOAuthWire.tokens(from: responseData(for: tokenRequest))
    }

    func responseData(for request: URLRequest) async throws -> Data {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            accountOAuthLogger.error("OAuth token endpoint network request failed")
            throw error
        }
        guard let response = response as? HTTPURLResponse else {
            accountOAuthLogger.error("OAuth token endpoint returned a non-HTTP response")
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        guard (200 ..< 300).contains(response.statusCode), data.count <= 32 * 1024 else {
            accountOAuthLogger.error(
                "OAuth token endpoint rejected response: status \(response.statusCode, privacy: .public)"
            )
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        return data
    }

    static let accountOrigin = CurfewServiceEndpoints.current.accountOrigin
    static let redirectURI = AccountOAuthClaimedCallback.redirectURI(for: .current)
}
