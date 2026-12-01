import AppKit
import AuthenticationServices
import Foundation
import OSLog

let accountOAuthLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "account-oauth"
)

enum AccountOAuthEnrollmentError: Error {
    case invalidClientID
    case invalidState
    case invalidVerifier
    case couldNotBuildAuthorizationURL
    case invalidCallback
    case stateMismatch
    case authorizationRejected
    case invalidResponse
    case missingPresentationAnchor
    case authenticationInProgress
    case browserCompletedConnectionFailed
    case accountMismatch
}

@MainActor
final class AccountOAuthAuthenticationGate {
    private var isActive = false

    func begin() throws {
        guard !isActive else {
            accountOAuthLogger.error("OAuth browser session already active")
            throw AccountOAuthEnrollmentError.authenticationInProgress
        }
        isActive = true
    }

    func finish() {
        isActive = false
    }
}

@MainActor
final class AccountOAuthPresentationContext: NSObject,
    ASWebAuthenticationPresentationContextProviding {
    weak var settingsWindow: NSWindow?
    private(set) var activePresentationWindow: NSWindow?

    func prepareForPresentation() throws {
        guard let settingsWindow else {
            accountOAuthLogger.error("OAuth presentation window unavailable")
            throw AccountOAuthEnrollmentError.missingPresentationAnchor
        }
        activePresentationWindow = settingsWindow
    }

    func finishPresentation() {
        activePresentationWindow = nil
    }

    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        precondition(
            activePresentationWindow != nil,
            "OAuth presentation was requested without the Settings window"
        )
        return activePresentationWindow!
    }
}

struct AccountOAuthTokens: Equatable {
    let accessToken: String
    let refreshToken: String
}

struct AccountOAuthGrant: Equatable {
    let tokens: AccountOAuthTokens
    let state: String
    let codeChallenge: String
    let subjectID: String?

    init(
        tokens: AccountOAuthTokens,
        state: String,
        codeChallenge: String,
        subjectID: String? = nil
    ) {
        self.tokens = tokens
        self.state = state
        self.codeChallenge = codeChallenge
        self.subjectID = subjectID
    }

    init(resourceTokens: AccountOAuthTokens, state: String, codeChallenge: String) {
        self.init(
            tokens: resourceTokens,
            state: state,
            codeChallenge: codeChallenge,
            subjectID: AccountOAuthTokenSubject.extract(from: resourceTokens.accessToken)
        )
    }
}
