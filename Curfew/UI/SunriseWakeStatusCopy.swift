import CurfewKit
import Foundation

/// The one sentence under "Wake this Mac for Sunrise": when the Mac will wake,
/// or what stops it and where to fix that.
nonisolated struct SunriseWakeStatusCopy: Equatable {
    /// The Settings page that fixes a blocked wake.
    enum Fix: Equatable {
        case protection
        case shutdown
    }

    let sentence: String
    let fix: Fix?

    static func resolve(
        wakeEnabled: Bool,
        curfewOn: Bool,
        status: SunriseWakeCoordinator.Status,
        plan: SunriseWakePlan?,
        now: Date
    ) -> SunriseWakeStatusCopy {
        guard wakeEnabled else {
            return .init(
                sentence: String(
                    localized: "Sunrise appears when you first use this Mac in the morning.",
                    comment: "Sunrise wake status when wake is disabled."
                ),
                fix: nil
            )
        }
        guard curfewOn else {
            return .init(
                sentence: String(
                    localized: "Curfew is off, so this Mac won't wake for Sunrise.",
                    comment: "Sunrise wake status when curfew is off."
                ),
                fix: nil
            )
        }
        return resolveEnabled(status: status, plan: plan, now: now, calendar: .current)
    }

    private static func resolveEnabled(
        status: SunriseWakeCoordinator.Status,
        plan: SunriseWakePlan?,
        now: Date,
        calendar: Calendar
    ) -> SunriseWakeStatusCopy {
        switch status {
        case .helperUnavailable:
            return .init(
                sentence: String(
                    localized: "This Mac can't wake without the Curfew helper. Set it up in Protection.",
                    comment: "Sunrise wake status when helper is unavailable."
                ),
                fix: .protection
            )
        case .requestRejected:
            return .init(
                sentence: String(
                    localized: "The Curfew helper didn't accept the wake. Repair it in Protection.",
                    comment: "Sunrise wake status when helper rejects wake."
                ),
                fix: .protection
            )
        case .batteryExcluded:
            return .init(
                sentence: String(
                    localized: """
                    This Mac is on battery, so it won't wake. Connect power or allow Sunrise on \
                    battery.
                    """,
                    comment: "Sunrise wake status when on battery."
                ),
                fix: nil
            )
        case .dismissed:
            return .init(
                sentence: String(
                    localized: "Sunrise is done for this morning.",
                    comment: "Sunrise wake status after dismissal."
                ),
                fix: nil
            )
        case .displayRequested:
            return .init(
                sentence: String(
                    localized: "Sunrise is on the screen now.",
                    comment: "Sunrise wake status while showing."
                ),
                fix: nil
            )
        case .scheduled, .waitingForSchedule, .disabled:
            return resolveScheduled(status: status, plan: plan, now: now, calendar: calendar)
        }
    }

    private static func resolveScheduled(
        status: SunriseWakeCoordinator.Status,
        plan: SunriseWakePlan?,
        now: Date,
        calendar: Calendar
    ) -> SunriseWakeStatusCopy {
        guard let plan else {
            return .init(
                sentence: String(
                    localized: "No working morning is coming up, so this Mac won't wake.",
                    comment: "Sunrise wake status when no morning is scheduled."
                ),
                fix: nil
            )
        }
        let when = moment(plan.wakeAt, now: now, calendar: calendar)
        if status == .scheduled {
            return .init(
                sentence: String(
                    localized: "This Mac will wake at \(when).",
                    comment: "Sunrise wake scheduled sentence."
                ),
                fix: nil
            )
        }
        return .init(
            sentence: String(
                localized: "Asking the Curfew helper to wake this Mac at \(when).",
                comment: "Sunrise wake pending sentence."
            ),
            fix: nil
        )
    }

    /// A shut-down Mac cannot wake itself, so auto-shutdown and Sunrise wake
    /// conflict. Shown only while wake is on.
    static func shutdownWarning(autoShutdownEnabled: Bool, wakeEnabled: Bool) -> String? {
        guard autoShutdownEnabled, wakeEnabled else { return nil }
        return String(
            localized: """
            Auto-shutdown is on. A Mac that has shut down can't wake, so Sunrise starts when \
            you turn it on.
            """,
            comment: "Warning explaining auto-shutdown conflicts with Sunrise wake."
        )
    }

    /// "6:30 AM today", "6:30 AM tomorrow" or "6:30 AM on Thursday", in the
    /// person's locale.
    private static func moment(_ date: Date, now: Date, calendar: Calendar) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) {
            return String(localized: "\(time) today", comment: "Clock time occurring today.")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "\(time) tomorrow", comment: "Clock time occurring tomorrow.")
        }
        let weekday = date.formatted(.dateTime.weekday(.wide))
        return String(localized: "\(time) on \(weekday)", comment: "Clock time on a named weekday.")
    }
}
