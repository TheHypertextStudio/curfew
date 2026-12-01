import CurfewKit
import Foundation

/// Runs interactive OAuth reauthorization for an already-enrolled Mac while
/// keeping existing keys and local state intact across cancellation or failure.
@MainActor
enum AccountReadyReauthorization {
    @discardableResult
    static func reconnect(
        _ enrollment: CurfewKit.AccountDeviceEnrollment,
        using controller: AccountEnrollmentController
    ) async -> Bool {
        switch controller.state {
        case .accountFree:
            break
        case .ready(let saved) where saved == enrollment:
            break
        default:
            return false
        }
        let owner: RemoteCommandEnrollment
        do {
            guard let saved = try controller.remoteCommandEnrollmentStore.load(),
                  saved.deviceID == enrollment.deviceID,
                  !saved.userID.isEmpty
            else {
                controller.enrollmentRetryError = AccountEnrollmentFailureCopy.unanchoredCheckpoint
                return false
            }
            owner = saved
        } catch {
            controller.enrollmentRetryError = AccountEnrollmentFailureCopy.unanchoredCheckpoint
            return false
        }
        controller.signInCancellationRequested = false
        controller.state = .signingIn
        controller.browserSignInURL = nil
        do {
            _ = try await controller.authenticate(expectedAccountUserID: owner.userID)
            do {
                try controller.markReconnectedEnrollmentReady(enrollment)
            } catch {
                controller.state = .storageUnavailable
                return false
            }
            return true
        } catch AccountOAuthEnrollmentError.accountMismatch {
            controller.enrollmentRetryError = AccountEnrollmentFailureCopy.wrongAccount
        } catch OAuthCredentialPersistenceError.storageUnavailable {
            controller.state = .storageUnavailable
            return false
        } catch is CancellationError {
            // The existing device and its credentials are untouched.
        } catch {
            controller.enrollmentRetryError = AccountEnrollmentFailureCopy
                .reauthorizationMessage(for: error)
        }
        controller.state = .ready(enrollment)
        return false
    }
}
