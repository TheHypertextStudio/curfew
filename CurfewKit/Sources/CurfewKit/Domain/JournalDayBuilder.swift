import Foundation

/// Builds ``JournalDayRecord`` values from the logs.
public enum JournalDayBuilder {
    /// One record per working day that has any Journal fact, ascending.
    /// Days off, and days with nothing recorded, produce no record.
    ///
    /// The override log fills in overrides only on days where the activity log
    /// has none, so an override written to both is counted once.
    public static func records(
        events: [ActivityEvent],
        reflections: [Reflection],
        overrideLog: [OverrideEvent] = [],
        calendar: Calendar,
        eveningCutoffHours: Int = 4
    ) -> [JournalDayRecord] {
        let journal = JournalCalendar(calendar: calendar, eveningCutoffHours: eveningCutoffHours)
        var days: [Date: DayAccumulator] = [:]
        fold(events, into: &days, journal: journal)
        foldFallbackOverrides(overrideLog, into: &days, journal: journal)
        fold(reflections, into: &days, journal: journal)
        return days.keys.sorted().compactMap { day in
            days[day]?.record(for: day)
        }
    }

    private static func fold(
        _ events: [ActivityEvent],
        into days: inout [Date: DayAccumulator],
        journal: JournalCalendar
    ) {
        for event in events.sorted(by: { $0.timestamp < $1.timestamp }) {
            switch event.kind {
            case .dayEnded:
                guard let ending = DayEnding(event: event) else { continue }
                let day = journal.workingDay(forEvening: ending.scheduledCurfew)
                days[day, default: DayAccumulator()].add(ending)
            case .extensionGranted:
                let day = journal.workingDay(forEvening: event.timestamp)
                days[day, default: DayAccumulator()].addExtension(event.minutesValue ?? 0)
            case .overrideGranted:
                let day = journal.workingDay(forEvening: event.timestamp)
                days[day, default: DayAccumulator()]
                    .addOverride(event.minutesValue ?? 0, reason: event.note)
            case .oneThingAnswered:
                guard let done = OneThingOutcome.done(from: event) else { continue }
                days[journal.workingDay(forEvening: event.timestamp), default: DayAccumulator()]
                    .oneThingDone = done
            case .sessionStarted, .sessionEnded, .warningEscalated, .lockoutStarted,
                 .lockoutEnded, .dayOff, .reflectionRecorded:
                continue
            }
        }
    }

    /// Runs after the activity log so an override written to both logs is
    /// counted once.
    private static func foldFallbackOverrides(
        _ overrideLog: [OverrideEvent],
        into days: inout [Date: DayAccumulator],
        journal: JournalCalendar
    ) {
        for entry in overrideLog.sorted(by: { $0.timestamp < $1.timestamp }) {
            let day = journal.workingDay(forEvening: entry.timestamp)
            guard days[day]?.hasLoggedOverride != true else { continue }
            days[day, default: DayAccumulator()].addFallbackOverride(
                entry.grantedDurationMinutes, reason: entry.reason
            )
        }
    }

    private static func fold(
        _ reflections: [Reflection],
        into days: inout [Date: DayAccumulator],
        journal: JournalCalendar
    ) {
        for reflection in reflections.sorted(by: { $0.timestamp < $1.timestamp }) {
            switch reflection.gate {
            case .morning:
                days[
                    journal.workingDay(forMorning: reflection.timestamp),
                    default: DayAccumulator()
                ]
                .addMorning(reflection)
            case .evening:
                days[
                    journal.workingDay(forEvening: reflection.timestamp),
                    default: DayAccumulator()
                ]
                .addEvening(reflection)
            }
        }
    }
}

/// Per-day fold used by ``JournalDayBuilder``.
private struct DayAccumulator {
    var ending: DayEnding?
    var extensionCount = 0
    var extensionMinutes = 0
    var overrideCount = 0
    var overrideMinutes = 0
    var overrideReasons: [String] = []
    var hasLoggedOverride = false
    var oneThing: String?
    var oneThingDone: Bool?
    var readiness: JournalRating?
    var eveningAnswers: [ReflectionAnswer] = []
    var eveningRating: JournalRating?

    mutating func add(_ candidate: DayEnding) {
        if let ending, ending.stoppedAt <= candidate.stoppedAt {
            return
        }
        ending = candidate
    }

    mutating func addExtension(_ minutes: Int) {
        extensionCount += 1
        extensionMinutes += minutes
    }

    mutating func addOverride(_ minutes: Int, reason: String?) {
        hasLoggedOverride = true
        addFallbackOverride(minutes, reason: reason)
    }

    mutating func addFallbackOverride(_ minutes: Int, reason: String?) {
        overrideCount += 1
        overrideMinutes += minutes
        if let reason, !reason.isEmpty {
            overrideReasons.append(reason)
        }
    }

    mutating func addMorning(_ reflection: Reflection) {
        for answer in reflection.answers {
            switch answer.promptID {
            case JournalPromptIDs.oneThing:
                if case .text(let text) = answer.value {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    oneThing = trimmed.isEmpty ? nil : trimmed
                }
            case JournalPromptIDs.readiness:
                readiness = JournalRating(answer.value)
            default:
                continue
            }
        }
    }

    mutating func addEvening(_ reflection: Reflection) {
        eveningAnswers = reflection.answers
        let ratings = reflection.answers.compactMap { answer in
            JournalRating(answer.value).map { (answer.promptID, $0) }
        }
        eveningRating = ratings.first { $0.0 == JournalPromptIDs.eveningRating }?.1
            ?? ratings.first?.1
    }

    func record(for day: Date) -> JournalDayRecord {
        JournalDayRecord(
            day: day,
            ending: ending,
            extensionCount: extensionCount,
            extensionMinutes: extensionMinutes,
            overrideCount: overrideCount,
            overrideMinutes: overrideMinutes,
            overrideReasons: overrideReasons,
            oneThing: oneThing,
            oneThingDone: oneThingDone,
            readiness: readiness,
            eveningAnswers: eveningAnswers,
            eveningRating: eveningRating
        )
    }
}
