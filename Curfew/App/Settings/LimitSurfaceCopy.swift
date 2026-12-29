import CurfewKit
import Foundation

/// Words for the weekly limits in Settings → Warnings and limits.
enum LimitSurfaceCopy {
    static let groupFooter = String(
        localized: "Raising a limit takes 24 hours to apply. Lowering one applies right away.",
        comment: "Footer explaining weekly limit cooldown."
    )

    static func value(_ value: Int, of limit: WeeklyLimit) -> String {
        switch limit {
        case .extensionCount, .overrideCount: value.formatted()
        case .extensionMinutes, .overrideMinutes: String(
                localized: "\(value) min",
                comment: "Abbreviated minutes duration."
            )
        }
    }

    static func waiting(_ raised: String, day: String, time: String, standing: String) -> String {
        String(
            localized: "Goes up to \(raised) on \(day) at \(time). Until then, \(standing) stands.",
            comment: "Pending limit increase schedule message."
        )
    }

    static func waitingForUnlock(_ raised: String, standing: String) -> String {
        String(
            localized: "Goes up to \(raised) once this Mac unlocks. Until then, \(standing) stands.",
            comment: "Pending limit increase waiting for unlock."
        )
    }

    static func keep(_ standing: String) -> String {
        String(localized: "Keep \(standing)", comment: "Button canceling a pending limit increase.")
    }

    static func keepAccessibility(_ title: String, standing: String) -> String {
        String(
            localized: "Keep \(title) at \(standing)",
            comment: "Accessibility label for canceling a pending limit increase."
        )
    }
}
