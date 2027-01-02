import CurfewKit
import Foundation

/// Today's one thing: the answer to the fixed morning text prompt
/// (``JournalPromptIDs/oneThing``) and whether it has been ticked.
///
/// Reads go through the same per-day Journal record the Journal uses, so
/// Today and the Journal agree. Writes go through the morning reflection log
/// and the one thing outcome event.
@MainActor
extension CurfewAppModel {
    /// Today's one thing, or `nil` when the morning has not named one.
    /// Memoised per day on the activity and reflection logs' mutation counts,
    /// so the once-a-second redraw does not query storage.
    var todaysOneThing: TodayOneThing? {
        let day = Calendar.current.startOfDay(for: currentTime)
        let key = OneThingCacheKey(
            day: day,
            activityMutations: activityRecorder.mutationCount,
            reflectionMutations: reflectionState.recorder.mutationCount,
            revision: runtimeState.oneThingRevision
        )
        if let cached = runtimeState.oneThingCache, cached.key == key {
            return cached.value
        }
        let record = journalDayRecords(in: day ... currentTime).first { $0.day == day }
        let value = record?.oneThing.map { TodayOneThing(
            text: $0,
            isDone: record?.oneThingDone == true
        ) }
        runtimeState.oneThingCache = (key, value)
        return value
    }

    /// Ticks or unticks today's one thing. Daytime ticks between 00:00 and
    /// 03:59 AM are shifted past the evening cutoff so they fold into today
    /// rather than mutating yesterday's Journal record.
    func setOneThingDone(_ done: Bool) {
        guard todaysOneThing != nil else { return }
        let calendar = Calendar.current
        let cutoff = calendar.startOfDay(for: currentTime)
            .addingTimeInterval(TimeInterval(journalCutoffHours * 3600) + 60)
        let anchor = state.phase == .locked ? eveningAnchorDate : max(currentTime, cutoff)
        recordOneThingOutcome(done: done, at: anchor)
        runtimeState.oneThingRevision += 1
        runtimeState.journalRevision += 1
    }

    private var journalCutoffHours: Int {
        JournalCalendar(calendar: .current).eveningCutoffHours
    }

    /// Saves `text` as today's one thing through the morning reflection log,
    /// as Sunrise would, and marks the morning answered so Sunrise does not ask
    /// again today. Returns `false` for blank text.
    @discardableResult
    func saveTodaysOneThing(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let previous = todaysOneThing
        let prompt = reflectionConfiguration.morningPrompts
            .first { $0.id == JournalPromptIDs.oneThing }
        let answer = ReflectionAnswer(
            promptID: JournalPromptIDs.oneThing,
            promptTextSnapshot: prompt?.text ?? voice.gateQuestion,
            value: .text(trimmed)
        )
        recordAndPublish(
            Reflection(timestamp: currentTime, gate: .morning, answers: [answer])
        )
        activityRecorder.recordReflectionRecorded(gate: .morning, at: currentTime)
        reflectionState.gatesResolvedToday.insert(.morning)
        runtimeState.oneThingRevision += 1
        runtimeState.journalRevision += 1
        // Editing a completed One Thing into a new goal must not leave the new
        // goal rendered struck through as Done.
        if previous?.isDone == true, previous?.text != trimmed {
            setOneThingDone(false)
        }
        return true
    }
}

/// Identifies one memoised read of today's one thing.
struct OneThingCacheKey: Equatable {
    let day: Date
    let activityMutations: Int
    let reflectionMutations: Int
    let revision: Int
}
