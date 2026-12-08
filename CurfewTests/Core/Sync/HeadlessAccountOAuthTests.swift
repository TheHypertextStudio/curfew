import AppKit
@testable import Curfew
import CurfewKit
import Foundation
import XCTest

@MainActor
final class HeadlessAccountOAuthTests: XCTestCase {
    func testOrdinarySignInWithoutWindowFailsBeforeOfferingURL() async {
        let service = AccountOAuthEnrollmentService(
            secretStore: NativeTransportMemorySecretStore(),
            endpoints: .staging,
            callbackRouter: AccountOAuthCallbackRouter()
        )
        var offeredURL = false
        do {
            _ = try await service.signIn(presentationWindow: nil) { _ in offeredURL = true }
            XCTFail("Ordinary sign-in requires its presentation window")
        } catch AccountOAuthEnrollmentError.missingPresentationAnchor {
            XCTAssertFalse(offeredURL)
        } catch {
            XCTFail("Unexpected sign-in error: \(error)")
        }
    }

    func testSignInWithoutWindowProvidesAuthorizationURL() async throws {
        let service = AccountOAuthEnrollmentService(
            secretStore: NativeTransportMemorySecretStore(),
            endpoints: .staging,
            callbackRouter: AccountOAuthCallbackRouter(),
            allowsHeadlessSignIn: true
        )
        var authorizationURL: URL?

        do {
            _ = try await service.signIn(presentationWindow: nil) { url in
                authorizationURL = url
                Task { @MainActor in service.cancelSignIn() }
            }
        } catch {}

        let url = try XCTUnwrap(authorizationURL, "Headless sign-in must offer the browser URL")
        XCTAssertEqual(url.host, CurfewServiceEndpoints.staging.accountOrigin.host)
    }
}
