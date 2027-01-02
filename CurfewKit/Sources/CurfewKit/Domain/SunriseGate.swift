import Foundation

/// Builds the Sunrise gate's pages from the enabled steps.
public enum SunriseGate {
    /// The one thing's prompt, asked in the active voice's words. Its
    /// identity is what the Journal and Today read.
    public static func oneThingPrompt(
        question: String = SunriseVoice.question
    ) -> ReflectionPrompt {
        ReflectionPrompt(id: JournalPromptIDs.oneThing, text: question, kind: .text)
    }

    /// Builds pages carrying the full ``SunriseEveningNote`` metadata.
    public static func pages(
        steps: [SunriseStep],
        morningPrompts: [ReflectionPrompt],
        eveningNote: SunriseEveningNote?,
        question: String = SunriseVoice.question
    ) -> [SunriseGatePage] {
        let note = normalizeNote(eveningNote)
        var pendingNote: SunriseEveningNote?
        var pages: [SunriseGatePage] = []
        for step in steps where step.isEnabled {
            if step.kind == .lastNightNote {
                pendingNote = note
                continue
            }
            if step.kind == .dailyPlan {
                pages.append(SunriseGatePage(
                    eveningNote: pendingNote, prompt: nil, isRequired: step.isRequired,
                    isDailyPlan: true
                ))
                pendingNote = nil
                continue
            }
            guard let prompt = resolvePrompt(
                for: step.kind, morningPrompts: morningPrompts, question: question
            ) else { continue }
            pages.append(SunriseGatePage(
                eveningNote: pendingNote, prompt: prompt, isRequired: step.isRequired
            ))
            pendingNote = nil
        }
        if let pendingNote {
            pages.append(SunriseGatePage(eveningNote: pendingNote, prompt: nil, isRequired: false))
        }
        return pages
    }

    /// Last night's note rides on the page of the next question; a note with
    /// nothing after it gets a page of its own. An empty note is left out.
    /// `question` is how the active voice asks for the one thing.
    public static func pages(
        steps: [SunriseStep],
        morningPrompts: [ReflectionPrompt],
        lastNightNote: String?,
        question: String = SunriseVoice.question
    ) -> [SunriseGatePage] {
        pages(
            steps: steps,
            morningPrompts: morningPrompts,
            eveningNote: lastNightNote.map { SunriseEveningNote(text: $0) },
            question: question
        )
    }

    private static func normalizeNote(_ eveningNote: SunriseEveningNote?) -> SunriseEveningNote? {
        guard let eveningNote else { return nil }
        let trimmed = eveningNote.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return SunriseEveningNote(
            text: trimmed,
            recordedAt: eveningNote.recordedAt,
            ratingValue: eveningNote.ratingValue,
            ratingScale: eveningNote.ratingScale,
            mood: eveningNote.mood
        )
    }

    private static func resolvePrompt(
        for kind: SunriseStepKind,
        morningPrompts: [ReflectionPrompt],
        question: String
    ) -> ReflectionPrompt? {
        let prompt: ReflectionPrompt? = switch kind {
        case .lastNightNote, .dailyPlan: nil
        case .oneThing: oneThingPrompt(question: question)
        case .readiness: morningPrompts.first { $0.id == JournalPromptIDs.readiness }
            ?? ReflectionDefaults.morningPrompts[1]
        case .question(let id): morningPrompts.first { $0.id == id }
        }
        guard let prompt,
              !prompt.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return prompt
    }
}

/// Today's Sunrise, read from saved morning reflections.
public enum SunriseDay {
    private static func todaysMornings(
        in reflections: [Reflection], now: Date, calendar: Calendar
    ) -> [Reflection] {
        reflections
            .filter { $0.gate == .morning && calendar.isDate($0.timestamp, inSameDayAs: now) }
            .sorted { $0.timestamp < $1.timestamp }
    }

    /// Whether Sunrise was completed today.
    public static func isComplete(
        in reflections: [Reflection], now: Date, calendar: Calendar
    ) -> Bool {
        !todaysMornings(in: reflections, now: now, calendar: calendar).isEmpty
    }

    /// Today's one thing, trimmed; `nil` when none was named.
    public static func oneThing(
        in reflections: [Reflection], now: Date, calendar: Calendar
    ) -> String? {
        for reflection in todaysMornings(in: reflections, now: now, calendar: calendar).reversed() {
            for answer in reflection.answers where answer.promptID == JournalPromptIDs.oneThing {
                if case .text(let text) = answer.value {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return trimmed
                    }
                }
            }
        }
        return nil
    }
}
