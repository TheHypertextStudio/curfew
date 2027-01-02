import CurfewKit
import Foundation
import ServiceManagement

extension PrivilegedHelperManager {
    enum Operation: Equatable {
        case install
        case remove
        case reconnect
        case loginItem
        case status
    }

    /// Plain user-facing message shown on the remove-helper row when removal
    /// itself failed.
    var removalError: String? {
        lastErrorOperation == .remove ? lastUserError : nil
    }

    static func userFacingMessage(for error: Error, during operation: Operation) -> String {
        if let rpcError = error as? PrivilegedDaemonRPCError {
            return rpcError.localizedDescription
        }
        if let enforcementError = error as? PrivilegedEnforcementError,
           enforcementError == .activeLockout {
            return PrivilegedDaemonRPCError.activeLockout.localizedDescription
        }
        if error is HelperMaintenanceError {
            return error.localizedDescription
        }
        return switch operation {
        case .install:
            "Curfew couldn't set up the Curfew helper. "
                + "Try again, or approve the macOS prompt if one appears."
        case .remove:
            "Curfew couldn't remove the Curfew helper. "
                + "Try again, or approve the macOS prompt if one appears."
        case .reconnect:
            "Curfew couldn't reconnect the Curfew helper. "
                + "Quit and reopen Curfew, or check Protection in Settings."
        case .loginItem:
            "Curfew couldn't update its login item. Check Login Items in System Settings."
        case .status:
            PrivilegedDaemonRPCError.unavailable.localizedDescription
        }
    }

    func recordFailure(
        _ error: Error,
        during operation: Operation,
        diagnosticMessage: String? = nil
    ) {
        lastError = diagnosticMessage ?? error.localizedDescription
        lastUserError = Self.userFacingMessage(for: error, during: operation)
        lastErrorOperation = operation
    }

    func clearError() {
        lastError = nil
        lastUserError = nil
        lastErrorOperation = nil
    }

    #if DEBUG
        func seedDemoStatus(
            daemon: SMAppService.Status = .notRegistered,
            login: SMAppService.Status = .notRegistered,
            connection: ConnectionState = .unavailable
        ) {
            setDaemonStatusForMaintenance(daemon)
            seedLoginStatus(login)
            connectionState = connection
            if connection == .ready {
                clearError()
            } else {
                lastError = "Background protection is not connected."
                lastUserError = PrivilegedDaemonRPCError.unavailable.localizedDescription
                lastErrorOperation = .status
            }
        }

        func seedDemoUnavailableError() {
            setDaemonStatusForMaintenance(.notRegistered)
            connectionState = .unavailable
            recordFailure(PrivilegedDaemonRPCError.unavailable, during: .status)
        }

        func seedConnectionStateForTesting(_ state: ConnectionState) {
            connectionState = state
        }
    #endif
}
