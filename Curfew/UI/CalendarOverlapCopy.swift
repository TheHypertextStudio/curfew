import Foundation

enum CalendarOverlapCopy {
    static func body(
        eventTitle: String, startTime: String, lockTime: String,
        canRequestExtension: Bool
    ) -> String {
        if canRequestExtension {
            return String(
                localized: """
                \(eventTitle) starts at \(startTime). Your Mac is scheduled to lock at \
                \(lockTime). You can request an extension in Curfew.
                """,
                comment: "Calendar overlap notification body when extension is available."
            )
        }
        return String(
            localized: "\(eventTitle) starts at \(startTime). Your Mac is scheduled to lock at \(lockTime).",
            comment: "Calendar overlap notification body when extension is unavailable."
        )
    }
}
