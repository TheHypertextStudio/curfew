import Foundation

enum NativeAccountSyncError: Error {
    case missingCredentials
    case invalidResponse
    case rejected(Int)
}

extension NativeAccountSyncTransport {
    static func isUnauthorized(_ error: Error) -> Bool {
        if case NativeAccountSyncError.rejected(401) = error {
            return true
        }
        return false
    }

    static func isTerminalSyncError(_ error: Error) -> Bool {
        switch error {
        case NativeAccountSyncError.missingCredentials,
             AccountOAuthTokenRefreshError.missingCredentials,
             AccountOAuthTokenRefreshError.rejected,
             NativeAccountSyncError.rejected(401),
             NativeAccountSyncError.rejected(403): true
        default: false
        }
    }
}
