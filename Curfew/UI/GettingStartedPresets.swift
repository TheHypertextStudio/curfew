import CurfewKit
import Foundation

/// How the nights in setup's schedule relate to each other.
enum SetupSchedulePattern: String, CaseIterable, Identifiable, Equatable {
    /// One curfew and one unlock, every night.
    case everyNight
    /// Friday and Saturday nights (and so Saturday and Sunday mornings) get
    /// their own times.
    case weekendsDiffer
    /// Every night has its own times, or is a night off.
    case eachNight

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .everyNight: String(localized: "Every night", comment: "Setup schedule choice.")
        case .weekendsDiffer: String(
                localized: "Later on weekends",
                comment: "Setup schedule choice."
            )
        case .eachNight: String(localized: "Day by day", comment: "Setup schedule choice.")
        }
    }

    /// The nights that move with `day`, itself included.
    func nights(sharingWith day: Weekday) -> [Weekday] {
        switch self {
        case .everyNight: Weekday.allCases
        case .weekendsDiffer:
            SetupWeekend.nights.contains(day) ? SetupWeekend.nights : SetupWeekend.weeknights
        case .eachNight: [day]
        }
    }
}

/// The nights whose rules carry the weekend times. A rule's unlock is the
/// next morning, so these two rules are also Saturday and Sunday mornings.
enum SetupWeekend {
    static let nights: [Weekday] = [.friday, .saturday]
    static let weeknights: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .sunday]
}

/// A named set of questions for the end of the day or for Sunrise. Prompt
/// identities are fixed so choosing a preset again keeps the Journal's
/// history attached to the same questions.
struct ReflectionPreset: Identifiable, Equatable {
    let id: String
    let label: String
    /// `nil` turns the questions off.
    let prompts: [ReflectionPrompt]?

    /// The preset these prompts and this switch match, if any.
    static func matching(
        _ prompts: [ReflectionPrompt], enabled: Bool, in presets: [ReflectionPreset]
    ) -> ReflectionPreset? {
        guard enabled else { return presets.first { $0.prompts == nil } }
        return presets.first { preset in
            preset.prompts.map { $0.map(\.id) == prompts.map(\.id) } ?? false
        }
    }

    /// The configuration with this preset applied to `gate`.
    func applied(
        to configuration: ReflectionConfiguration, gate: ReflectionGate
    ) -> ReflectionConfiguration {
        var next = configuration
        switch gate {
        case .evening:
            next.eveningEnabled = prompts != nil
            if let prompts {
                next.eveningPrompts = prompts
            }
        case .morning:
            next.morningEnabled = prompts != nil
            if let prompts {
                next.morningPrompts = prompts
            }
        }
        return next
    }

    private static func id(_ suffix: String) -> UUID {
        UUID(uuidString: "C0000000-0000-0000-0000-0000000000\(suffix)")!
    }

    /// End of day. The first is the default set.
    static let evening: [ReflectionPreset] = {
        let defaults = ReflectionDefaults.eveningPrompts
        let finished = defaults[0]
        let continueNext = defaults[1]
        let howItWent = defaults[2]
        return [
            ReflectionPreset(
                id: "wrap-up",
                label: String(
                    localized: "Wrap up",
                    comment: "Setup choice of reflection questions."
                ),
                prompts: defaults
            ),
            ReflectionPreset(
                id: "quick",
                label: String(localized: "Quick", comment: "Setup choice of reflection questions."),
                prompts: [continueNext, howItWent]
            ),
            ReflectionPreset(
                id: "work",
                label: String(localized: "Work", comment: "Setup choice of reflection questions."),
                prompts: [
                    finished,
                    ReflectionPrompt(id: id("11"), text: "What got in the way?", kind: .text),
                    continueNext,
                    ReflectionPrompt(id: id("12"), text: "How focused were you?", kind: .rating)
                ]
            ),
            ReflectionPreset(
                id: "gratitude",
                label: String(
                    localized: "Gratitude",
                    comment: "Setup choice of reflection questions."
                ),
                prompts: [
                    ReflectionPrompt(id: id("13"), text: "What went well today?", kind: .text),
                    ReflectionPrompt(id: id("14"), text: "What are you grateful for?", kind: .text),
                    ReflectionPrompt(id: id("15"), text: "How do you feel?", kind: .mood)
                ]
            ),
            ReflectionPreset(
                id: "off",
                label: String(localized: "None", comment: "Setup choice of reflection questions."),
                prompts: nil
            )
        ]
    }()

    /// Sunrise. The first is the default set. Every set keeps "What is today
    /// for?", which Today and the Journal read as the one thing.
    static let morning: [ReflectionPreset] = {
        let defaults = ReflectionDefaults.morningPrompts
        let oneThing = defaults[0]
        return [
            ReflectionPreset(
                id: "one-thing-ready",
                label: String(localized: "Focus", comment: "Setup choice of reflection questions."),
                prompts: defaults
            ),
            ReflectionPreset(
                id: "one-thing",
                label: String(
                    localized: "Just one thing",
                    comment: "Setup choice of reflection questions."
                ),
                prompts: [oneThing]
            ),
            ReflectionPreset(
                id: "plan",
                label: String(
                    localized: "Plan the day",
                    comment: "Setup choice of reflection questions."
                ),
                prompts: [
                    oneThing,
                    ReflectionPrompt(id: id("21"), text: "What could get in the way?", kind: .text),
                    defaults[1]
                ]
            ),
            ReflectionPreset(
                id: "off",
                label: String(localized: "None", comment: "Setup choice of reflection questions."),
                prompts: nil
            )
        ]
    }()
}

/// When the warnings before curfew start. Each keeps five stages so the
/// engine's escalation (and the countdown that stays on screen) is unchanged.
struct WarningPreset: Identifiable, Equatable {
    let id: String
    let label: String
    let intervals: WarningIntervals

    static let all: [WarningPreset] = [
        WarningPreset(id: "hour", label: "1 hour", intervals: WarningIntervals(
            thirtyMinutes: 60, fifteenMinutes: 30, fiveMinutes: 10, twoMinutes: 5, oneMinute: 1
        )),
        WarningPreset(id: "half-hour", label: "30 minutes", intervals: .default),
        WarningPreset(id: "quarter-hour", label: "15 minutes", intervals: WarningIntervals(
            thirtyMinutes: 15, fifteenMinutes: 10, fiveMinutes: 5, twoMinutes: 2, oneMinute: 1
        ))
    ]

    static func matching(_ intervals: WarningIntervals) -> WarningPreset? {
        all.first { $0.intervals == intervals.normalized }
    }

    /// The minutes before curfew at which a warning shows, earliest first.
    static func minutes(_ intervals: WarningIntervals) -> [Int] {
        let value = intervals.normalized
        return [
            value.thirtyMinutes, value.fifteenMinutes, value.fiveMinutes,
            value.twoMinutes, value.oneMinute
        ]
    }
}
