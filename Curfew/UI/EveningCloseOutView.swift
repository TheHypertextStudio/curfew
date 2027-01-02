import CurfewKit
import SwiftUI

extension EnvironmentValues {
    /// The one thing the close-out asks about, supplied directly by previews
    /// and snapshots instead of being read from the activity log.
    @Entry var eveningOneThingPreview: String?
}

/// The evening close-out as a value: whether it asks about the one thing,
/// the answer, and what may be saved.
struct EveningCloseOut: Equatable {
    let oneThing: String?
    var oneThingDone: Bool?

    init(oneThing: String?, oneThingDone: Bool? = nil) {
        let trimmed = oneThing?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.oneThing = (trimmed?.isEmpty ?? true) ? nil : trimmed
        self.oneThingDone = oneThingDone
    }

    var asksOneThing: Bool {
        oneThing != nil
    }

    func canSave(hasAnswers: Bool) -> Bool {
        hasAnswers || (asksOneThing && oneThingDone != nil)
    }

    /// Passes the yes or no to `store` when the question was asked and answered.
    func record(_ store: (Bool) -> Void) {
        guard asksOneThing, let oneThingDone else { return }
        store(oneThingDone)
    }

    /// The morning's one thing for the working day the lock at `lock` ended.
    static func oneThing(
        in records: [JournalDayRecord], forLockAt lock: Date, calendar: Calendar
    ) -> String? {
        let day = JournalCalendar(calendar: calendar).workingDay(forEvening: lock)
        return records.first { calendar.isDate($0.day, inSameDayAs: day) }?.oneThing
    }
}

/// "Close out the day", asked on the lock's own scene: the yes or no about
/// the one thing, then the person's evening questions. Saving or skipping
/// never weakens the lock.
struct EveningReflectionCard: View {
    @Environment(CurfewAppModel.self) private var model
    let usesSolidPanels: Bool
    var appliesPanelSurface = true
    @Environment(\.eveningOneThingPreview) private var previewOneThing

    private var voice: VoicePack {
        model.voice
    }

    var body: some View {
        let draft = model.reflectionDraft(for: .evening)
        let closeOut = EveningCloseOut(
            oneThing: previewOneThing ?? draft.oneThingText,
            oneThingDone: draft.oneThingDone
        )
        VStack(alignment: .leading, spacing: CurfewSpacing.large) {
            VStack(alignment: .leading, spacing: CurfewSpacing.xSmall) {
                Text(voice.closeOutTitle)
                    .sundownFont(.title, size: 22)
                Text(voice.closeOutSubtitle)
                    .sundownFont(.body, size: 15)
                    .foregroundStyle(SundownPalette.supportingText)
            }
            if let oneThing = closeOut.oneThing {
                OneThingQuestion(
                    voice: voice, oneThing: oneThing, answer: draft.oneThingDone
                ) { done in
                    draft.oneThingDone = done
                }
            }
            ReflectionFormView(
                draft: draft,
                submitLabel: voice.closeOutSave,
                skipLabel: voice.closeOutSkip,
                usesSolidPanels: usesSolidPanels,
                emptyTitle: voice.noQuestionsTitle,
                emptyDetail: voice.noQuestionsDetail,
                extraAnswerGiven: draft.oneThingDone != nil,
                onSubmit: { answers in
                    model.saveEveningCloseOut(answers: answers, closeOut: closeOut)
                },
                onSkip: {
                    model.skipReflection(gate: .evening)
                }
            )
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .padding(CurfewSpacing.xLarge)
        .frame(maxWidth: 520, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(OptionalNightPanel(enabled: appliesPanelSurface))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(voice.closeOutTitle)
        .onAppear {
            // Seed the draft once from the Journal log without overwriting a
            // choice the user already made on this or another display.
            guard draft.oneThingText == nil else { return }
            if let previewOneThing {
                draft.oneThingText = previewOneThing
            } else if let status = model.eveningOneThingStatus {
                draft.oneThingText = status.text
                if draft.oneThingDone == nil {
                    draft.oneThingDone = status.done
                }
            }
        }
    }
}

/// "Did you do the one thing?" with a stacked quote block so long intentions
/// stay readable above the Yes / No choice pair.
private struct OneThingQuestion: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let voice: VoicePack
    let oneThing: String
    let answer: Bool?
    let choose: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            Text(voice.oneThingQuestion)
                .sundownFont(.strong, size: 17)
            VStack(alignment: .leading, spacing: 6) {
                Text(OneThingView.normalizedText(oneThing))
                    .sundownFont(.body, size: 15)
                    .lineSpacing(3)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if answer == true {
                    Label("Marked done earlier", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SundownPalette.glow.opacity(0.92))
                        .transition(.opacity)
                }
            }
            .padding(CurfewSpacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                SundownPalette.warmWhite.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            HStack(spacing: CurfewSpacing.small) {
                choice(voice.oneThingYes, value: true)
                choice(voice.oneThingNo, value: false)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: answer
        )
        .accessibilityElement(children: .contain)
    }

    /// Yes and No read as a pair of choices: outlined until chosen, then
    /// filled ember, the only accent.
    private func choice(_ title: String, value: Bool) -> some View {
        let chosen = value == answer
        return Button {
            choose(value)
        } label: {
            HStack(spacing: 4) {
                if chosen {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .transition(.opacity)
                }
                Text(title)
            }
        }
        .buttonStyle(SceneChoiceButtonStyle(chosen: chosen, capsule: true))
        .overlay {
            Capsule().strokeBorder(
                chosen ? SundownPalette.warmWhite : SundownPalette.warmWhite.opacity(0.28),
                lineWidth: chosen ? 1.5 : 1
            )
        }
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityLabel("\(title), \(voice.oneThingQuestion)")
    }
}
