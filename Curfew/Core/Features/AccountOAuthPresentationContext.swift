import AppKit
import AuthenticationServices
import Foundation
import OSLog

private let presentationLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "account-oauth"
)

@MainActor
final class AccountOAuthPresentationContext: NSObject,
    ASWebAuthenticationPresentationContextProviding {
    weak var settingsWindow: NSWindow?
    private(set) var activePresentationWindow: NSWindow?

    func prepareForPresentation() throws {
        guard let settingsWindow else {
            presentationLogger.error("OAuth presentation window unavailable")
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
