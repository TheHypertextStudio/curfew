import CurfewKit
import Foundation

enum AccountEnrollmentFailureCopy {
    static let authorization = String(
        localized: """
        Curfew didn’t connect this Mac. Finish in the browser, then try again. \
        Remote control is still off.
        """,
        comment: "Error when browser authorization did not finish."
    )
    static let deviceConnection = String(
        localized: """
        You’re signed in. Curfew couldn’t connect this Mac, so remote control is still off. \
        Try again.
        """,
        comment: "Error when sign-in succeeded but device linking failed."
    )
    static let browserCompleted = String(
        localized: """
        You’re signed in in the browser. Curfew couldn’t finish connecting this Mac. \
        Your browser session is still active; try again.
        """,
        comment: "Error when browser session is active but device connection failed."
    )
    static let retryConnection = String(
        localized: """
        Curfew still couldn’t finish connecting this Mac. No new sign-in is needed; try again.
        """,
        comment: "Error prompting retry without re-signing in."
    )
    static let reauthorization = String(
        localized: """
        Curfew can’t use this sign-in anymore. Sign in again to connect this Mac. \
        Remote control is still off.
        """,
        comment: "Error when saved credentials require reauthorization."
    )
    static func reauthorizationMessage(for error: Error) -> String {
        if case AccountOAuthEnrollmentError.browserCompletedConnectionFailed = error {
            return browserCompleted
        }
        return reauthorization
    }

    static let wrongAccount = String(
        localized: """
        That sign-in belongs to a different Curfew account. Use the original account \
        to finish connecting this Mac. Your saved device has not changed.
        """,
        comment: "Error when reauthorization used a different account."
    )
    static let unanchoredCheckpoint = String(
        localized: """
        Curfew cannot safely confirm which account owns this saved Mac. \
        Contact support before trying another account.
        """,
        comment: "Error when local device ownership cannot be verified."
    )
}
