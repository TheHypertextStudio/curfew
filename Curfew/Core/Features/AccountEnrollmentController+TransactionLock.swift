import CurfewKit
import Foundation

extension AccountEnrollmentController {
    func acquireEnrollmentLock() -> Bool {
        if transactionLock != nil {
            return true
        }
        do {
            transactionLock = try AccountEnrollmentProcessLock(
                name: ".account-enrollment.lock",
                testURL: transactionLockTestURL
            )
            return true
        } catch AccountOAuthEnrollmentError.authenticationInProgress {
            return reportEnrollmentLockFailure(
                "Another account connection is in progress. Finish it before trying again."
            )
        } catch {
            return reportEnrollmentLockFailure(
                "Curfew cannot access account connection storage. Check this Mac and try again."
            )
        }
    }

    private func reportEnrollmentLockFailure(_ message: String) -> Bool {
        switch state {
        case .accountFree, .failed: state = .failed(message)
        default: enrollmentRetryError = message
        }
        return false
    }

    func releaseEnrollmentLockIfFinished() {
        switch state {
        case .accountFree, .failed, .storageUnavailable, .ready:
            transactionLock = nil
        default:
            break
        }
    }
}
