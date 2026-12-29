import CurfewKit
import Foundation

/// A preview of the action the app will apply, using current settings rather
/// than trusting an assistant's description or requested duration.
struct ConsentPresentation {
    let summary: String
    let detail: String
    let canApprove: Bool

    init(
        request: MCPPendingRequest,
        schedule: WeeklySchedule,
        extensionMinutes: Int,
        canRequestExtension: Bool,
        extensionsRemaining: Int,
        pendingScheduleChange: PendingScheduleChange? = nil
    ) {
        guard request.status == .pending,
              let data = request.argumentsJSON.data(using: .utf8),
              let args = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            self = .unavailable
            return
        }
        switch request.tool {
        case .requestExtension:
            self.summary = String(
                localized: "Extend this session by \(extensionMinutes) minute(s).",
                comment: "Consent preview summarizing an extension request."
            )
            if extensionsRemaining <= 0 {
                self.detail = String(
                    localized: "No extensions left this week.",
                    comment: "Consent detail when extension budget is empty."
                )
            } else {
                self.detail = canRequestExtension
                    ? String(
                        localized: "Uses one of your remaining weekly extensions.",
                        comment: "Consent detail explaining extension cost."
                    )
                    : String(
                        localized: "An extension is no longer available for this session.",
                        comment: "Consent detail when extension is unavailable."
                    )
            }
            self.canApprove = canRequestExtension && extensionsRemaining > 0
        case .requestOverride:
            self.summary = String(
                localized: "Overrides need your confirmation in Curfew.",
                comment: "Consent summary for override requests."
            )
            self.detail = String(
                localized: "Open the lockout screen to request an override.",
                comment: "Consent detail for override requests."
            )
            self.canApprove = false
        case .setSchedule:
            self = Self.schedulePreview(args, schedule: schedule, pending: pendingScheduleChange)
        }
    }

    private static let unavailable = ConsentPresentation(
        summary: String(
            localized: "This request can't be reviewed.",
            comment: "Fallback consent summary for invalid request."
        ),
        detail: String(
            localized: "Deny it and ask the assistant to send a new request.",
            comment: "Fallback consent detail for invalid request."
        ),
        canApprove: false
    )

    private init(summary: String, detail: String, canApprove: Bool) {
        self.summary = summary
        self.detail = detail
        self.canApprove = canApprove
    }

    private static func schedulePreview(
        _ args: [String: Any], schedule: WeeklySchedule, pending: PendingScheduleChange?
    ) -> ConsentPresentation {
        let weekdays: [String: Weekday] = [
            "monday": .monday, "tuesday": .tuesday, "wednesday": .wednesday,
            "thursday": .thursday, "friday": .friday, "saturday": .saturday, "sunday": .sunday
        ]
        guard let name = args["weekday"] as? String,
              let weekday = weekdays[name.lowercased()],
              let lockText = args["lock_time"] as? String,
              let lock = minutes(lockText),
              let rule = proposedRule(args, current: schedule.rule(for: weekday), lock: lock)
        else { return .unavailable }
        let current = schedule.rule(for: weekday)
        var proposed = schedule
        proposed.rules[weekday] = rule
        let summary = scheduleSummary(weekday: weekday, rule: rule, lock: lock)
        let classification = SchedulePolicyEngine().classifyChange(from: schedule, to: proposed)
        var detail = classificationDetail(classification) + pendingDetail(
            pending, schedule: schedule, proposed: proposed, classification: classification
        )
        if current.mode != .time, !rule.isDayOff {
            let prefix = String(
                localized: "Switches this day to a time-based curfew.",
                comment: "Consent prefix when schedule mode switches to time."
            )
            detail = "\(prefix) \(detail)"
        }
        return ConsentPresentation(summary: summary, detail: detail, canApprove: true)
    }

    private static func scheduleSummary(weekday: Weekday, rule: DayRule, lock: Int) -> String {
        let dayName = weekday.localizedShortName()
        let lockClock = clock(lock)
        let unlockClock = clock(rule.unlockMinutes)
        if rule.isDayOff {
            return String(
                localized: "Make \(dayName) a day off.",
                comment: "Consent summary making a weekday a day off."
            )
        }
        if rule.unlockMinutes <= lock {
            return String(
                localized: "\(dayName): lock at \(lockClock); unlock at \(unlockClock) the next day.",
                comment: "Consent summary for overnight schedule rule."
            )
        }
        return String(
            localized: "\(dayName): lock at \(lockClock); unlock at \(unlockClock).",
            comment: "Consent summary for same-day schedule rule."
        )
    }

    private static func classificationDetail(_ classification: ScheduleChangeClassification)
        -> String {
        switch classification {
        case .weaker:
            String(
                localized: "This change waits at least 24 hours and until any active lockout ends.",
                comment: "Consent detail for weaker schedule change."
            )
        case .stricter:
            String(
                localized: "This change takes effect at the next midnight.",
                comment: "Consent detail for stricter schedule change."
            )
        case .noChange:
            String(
                localized: "This matches your current schedule.",
                comment: "Consent detail for no-op schedule change."
            )
        }
    }

    private static func proposedRule(
        _ args: [String: Any],
        current: DayRule,
        lock: Int
    ) -> DayRule? {
        let unlock: Int
        if let value = args["unlock_time"] {
            guard let text = value as? String,
                  let parsed = minutes(text) else { return nil }
            unlock = parsed
        } else {
            unlock = current.unlockMinutes
        }
        let isDayOff: Bool
        if let value = args["is_day_off"] {
            if let flag = value as? Bool {
                isDayOff = flag
            } else if let text = value as? String, ["true", "false"].contains(text.lowercased()) {
                isDayOff = (text as NSString).boolValue
            } else {
                return nil
            }
        } else {
            isDayOff = current.isDayOff
        }
        return DayRule(
            isDayOff: isDayOff, lockMinutes: lock, unlockMinutes: unlock,
            exception: current.exception
        )
    }

    private static func pendingDetail(
        _ pending: PendingScheduleChange?, schedule: WeeklySchedule,
        proposed: WeeklySchedule, classification: ScheduleChangeClassification
    ) -> String {
        guard let pending else { return "" }
        let discarded = Weekday.allCases.filter {
            pending.proposedSchedule.rule(for: $0) != schedule.rule(for: $0)
                && pending.proposedSchedule.rule(for: $0) != proposed.rule(for: $0)
        }.map { $0.localizedShortName() }.formatted(.list(type: .and))
        var detail = classification == .noChange
            ? " " + String(
                localized: "Cancels your pending schedule change.",
                comment: "Consent detail canceling pending schedule change."
            )
            : " " + String(
                localized: "Replaces your pending schedule change and restarts its waiting period.",
                comment: "Consent detail replacing pending schedule change."
            )
        if !discarded.isEmpty {
            detail += " " + String(
                localized: "Discards pending edits for \(discarded).",
                comment: "Consent detail listing discarded weekday edits."
            )
        }
        return detail
    }

    private static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0 ..< 24).contains(hour), (0 ..< 60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    private static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}
