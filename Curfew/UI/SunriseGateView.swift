import CurfewKit
import SwiftUI

/// The Sunrise gate, drawn on the Horizon sky by ``RestScreenView`` under its
/// small clock. The sky holds "Morning."; the ground holds what the person
/// does: last night's note, the question, and "Start the day".
///
/// One page at a time. A required step cannot be skipped, any non-empty
/// answer satisfies it, and a page that cannot be read leaves only "Start the
/// day", so the person is never trapped. Return moves on.
struct SunriseGateView: View {
    /// A still page for previews: nothing takes focus, nothing can be pressed,
    /// nothing is answered or recorded.
    struct Preview {
        let page: SunriseGatePage?
        let isLastPage: Bool
    }

    var preview: Preview?

    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.coveringInput) private var coveringInput
    @FocusState private var fieldFocused: Bool
    @State private var previewDraft = ReflectionDraft(prompts: [])
    /// The page whose main button was pressed before its required answer.
    @State private var pageAskedToAnswer: Int?

    private var page: SunriseGatePage? {
        preview.map(\.page) ?? model.currentSunrisePage
    }

    private var draft: ReflectionDraft {
        preview == nil ? model.reflectionState.morningDraft : previewDraft
    }

    private var canSkip: Bool {
        guard let preview else { return model.canSkipSunrisePage }
        return preview.page?.prompt != nil && preview.page?.isRequired == false
    }

    private var canAdvance: Bool {
        guard let preview else { return model.canAdvanceSunrise }
        return preview.page?.canAdvance(with: nil) ?? true
    }

    private var isLastPage: Bool {
        preview?.isLastPage ?? model.isLastSunrisePage
    }

    /// What ``RestScreenView`` stacks above this view: its top padding, the
    /// small clock and the spacing after it. Used to place the ground block
    /// just below the horizon, where the prototype puts it.
    static let chromeAbove: CGFloat = 32 + 78 + 18
    private static let chromeBelow: CGFloat = 32

    /// The headline as VoiceOver reads it. A one-word line such as "Morning."
    /// reads the same without its full stop, and without it the label is not
    /// mistaken for an identifier.
    static func spokenHeadline(_ headline: String) -> String {
        headline.hasSuffix(".") ? String(headline.dropLast()) : headline
    }

    var body: some View {
        GeometryReader { geometry in
            let screen = geometry.size.height + Self.chromeAbove + Self.chromeBelow
            VStack(spacing: 0) {
                Color.clear.frame(height: max(0, screen * 0.19 - Self.chromeAbove))
                Text(model.voice.gateHeadline)
                    .sundownFont(.title, size: 76)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .accessibilityLabel(Self.spokenHeadline(model.voice.gateHeadline))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: CurfewSpacing.xLarge)
                ground
                    .frame(maxWidth: min(880, geometry.size.width * 0.66), alignment: .leading)
                    .frame(
                        minHeight: max(
                            0,
                            geometry.size.height - (screen * 0.775 - Self.chromeAbove)
                        ),
                        alignment: .top
                    )
            }
            .frame(width: geometry.size.width)
        }
        .containerRelativeFrame(.vertical) { length, _ in
            max(320, length - Self.chromeAbove - Self.chromeBelow)
        }
        .allowsHitTesting(preview == nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sunrise")
        .accessibilityAction(.escape) { model.leaveGate() }
        .accessibilityIdentifier("sunrise-gate")
    }

    private var ground: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.large) {
            if let note = page?.note {
                Label(model.voice.lastNight(note), horizonSymbol: .lastNight)
                    .sundownFont(.strong, size: 17)
                    .foregroundStyle(SundownPalette.supportingText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sunrise-last-night")
            }
            if let prompt = page?.prompt {
                switch prompt.kind {
                case .text:
                    HStack(alignment: .center, spacing: CurfewSpacing.large) {
                        answerField(prompt)
                        actions(inline: true)
                    }
                    .overlay(alignment: .bottomLeading) { answerReminder(prompt) }
                case .rating, .mood:
                    Text(prompt.text)
                        .sundownFont(.display, size: 44)
                        .foregroundStyle(SundownPalette.warmWhite)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .center, spacing: CurfewSpacing.large) {
                        Group {
                            if prompt.kind == .rating {
                                SunriseRatingPicker(prompt: prompt, draft: draft)
                            } else {
                                SunriseMoodPicker(prompt: prompt, draft: draft)
                            }
                        }
                        .coveringControl()
                        Spacer(minLength: CurfewSpacing.large)
                        actions(inline: true)
                    }
                    .overlay(alignment: .bottomLeading) { answerReminder(prompt) }
                }
            } else {
                actions(inline: false)
            }
        }
        .id(model.sunriseRuntime.pageIndex)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.3),
            value: model.sunriseRuntime.pageIndex
        )
        .task(id: model.sunriseRuntime.pageIndex) {
            guard preview == nil else { return }
            // The window becomes key a moment after it is ordered in.
            try? await Task.sleep(for: .milliseconds(150))
            // Asking for focus takes it from the window being typed in.
            if coveringInput?.takesKeyboard ?? true {
                fieldFocused = true
            }
        }
        .onKeyboardReturn {
            guard preview == nil else { return }
            await refocusField()
        }
    }

    private func refocusField() async {
        // Focus lost to another window can still read as held here.
        fieldFocused = false
        await Task.yield()
        fieldFocused = true
    }

    /// The main button was pressed before the required answer. Without a
    /// visible reply, the screen looks frozen.
    private func askForAnswer() {
        pageAskedToAnswer = model.sunriseRuntime.pageIndex
        AccessibilityNotification.Announcement(Self.reminder(for: page?.prompt)).post()
        Task { await refocusField() }
    }

    private static func reminder(for prompt: ReflectionPrompt?) -> String {
        prompt?.kind == .text ? SunriseVoice.typeFirst : SunriseVoice.pickFirst
    }

    /// Hangs below the answer from a frame with no height, so showing it
    /// moves nothing. An alignment guide in here would be lost, because an
    /// overlay ignores the guides of views inside an `if`.
    private func answerReminder(_ prompt: ReflectionPrompt) -> some View {
        Group {
            if !canAdvance, pageAskedToAnswer == model.sunriseRuntime.pageIndex {
                Text(Self.reminder(for: prompt))
                    .sundownFont(.strong, size: 17)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .fixedSize()
                    .accessibilityIdentifier("sunrise-reminder")
            }
        }
        .frame(height: 0, alignment: .top)
        .offset(y: CurfewSpacing.small)
    }

    private func answerField(_ prompt: ReflectionPrompt) -> some View {
        VStack(spacing: CurfewSpacing.small) {
            TextField(
                "", text: textBinding(prompt.id),
                prompt: Text(prompt.text).foregroundStyle(SundownPalette.warmWhite.opacity(0.6))
            )
            .textFieldStyle(.plain)
            .sundownFont(.display, size: 48)
            .foregroundStyle(SundownPalette.warmWhite)
            .focused($fieldFocused)
            .onSubmit { pressPrimary() }
            .accessibilityLabel(prompt.text)
            .accessibilityIdentifier("sunrise-answer")
            .coveringControl()
            Rectangle()
                .fill(SundownPalette.warmWhite.opacity(fieldFocused ? 0.8 : 0.5))
                .frame(height: 2)
                .accessibilityHidden(true)
        }
    }

    private func actions(inline: Bool) -> some View {
        HStack(spacing: CurfewSpacing.large) {
            if !inline {
                Spacer(minLength: 0)
            }
            if canSkip {
                Button(SunriseVoice.skip) { model.skipSunrisePage() }
                    .buttonStyle(.plain)
                    .sundownFont(.button, size: 15)
                    .foregroundStyle(SundownPalette.supportingText)
                    .accessibilityIdentifier("sunrise-skip")
            }
            primaryButton
        }
        .fixedSize(horizontal: inline, vertical: false)
        .coveringControl()
    }

    /// The one primary action, at the shared primary size. Until a required
    /// answer is given it stays full size but turns into an outlined, muted
    /// capsule, so it reads as waiting rather than as a smaller control.
    ///
    /// One control takes the press in both looks and decides what to do when it
    /// is pressed, so a click never depends on a control that was swapped in
    /// under a resting pointer.
    private var primaryButton: some View {
        primaryLook
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay {
                Button(action: pressPrimary) {
                    Color.clear.contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(canAdvance ? .defaultAction : nil)
                .accessibilityLabel(isLastPage ? model.voice.gateAction : SunriseVoice.next)
                .accessibilityHint(canAdvance ? "" : "Answer the question first.")
                .accessibilityIdentifier("sunrise-start")
            }
    }

    private func pressPrimary() {
        guard preview == nil else { return }
        if model.canAdvanceSunrise {
            model.advanceSunrise()
        } else {
            askForAnswer()
        }
    }

    @ViewBuilder
    private var primaryLook: some View {
        if canAdvance {
            Button {} label: { primaryLabel }
                .buttonStyle(.horizonGlassProminent)
                .focusable(false)
        } else {
            // Same footprint as the primary capsule, drawn as an outline.
            primaryLabel
                .sundownFont(.button, size: 15)
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.55))
                .padding(.horizontal, CurfewSpacing.large)
                .padding(.vertical, CurfewSpacing.small)
                .overlay(Capsule().inset(by: 0.5).stroke(
                    SundownPalette.warmWhite.opacity(0.45), lineWidth: 1
                ))
        }
    }

    @ViewBuilder
    private var primaryLabel: some View {
        if isLastPage {
            Label(model.voice.gateAction, horizonSymbol: .sunrise)
        } else {
            Text(SunriseVoice.next)
        }
    }

    private func textBinding(_ id: UUID) -> Binding<String> {
        let draft = draft
        return Binding(
            get: {
                if case .text(let text) = draft.values[id] {
                    return text
                }
                return ""
            },
            set: { draft.values[id] = .text($0) }
        )
    }
}

/// A 1…N rating on the ground: one circle per value, the chosen one ember.
private struct SunriseRatingPicker: View {
    let prompt: ReflectionPrompt
    @Bindable var draft: ReflectionDraft
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 52

    var body: some View {
        let scale = max(2, prompt.ratingMax)
        let chosen: Int = if case .rating(let value, _) = draft.values[prompt.id] {
            value
        } else {
            0
        }
        HStack(spacing: CurfewSpacing.small) {
            ForEach(1 ... scale, id: \.self) { value in
                Button {
                    draft.values[prompt.id] = .rating(value: value, scale: scale)
                } label: {
                    Text("\(value)")
                        .sundownFont(.button, size: 20)
                        .frame(width: size, height: size)
                        .background(
                            value == chosen ? CurfewTheme.accentFill : SundownPalette.warmWhite
                                .opacity(0.14),
                            in: Circle()
                        )
                        .foregroundStyle(SundownPalette.warmWhite)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(value) out of \(scale)")
                .accessibilityAddTraits(value == chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt.text)
    }
}

/// A five-point mood pick on the ground.
private struct SunriseMoodPicker: View {
    let prompt: ReflectionPrompt
    @Bindable var draft: ReflectionDraft

    var body: some View {
        let chosen: ReflectionMood? = if case .mood(let mood) = draft.values[prompt.id] {
            mood
        } else {
            nil
        }
        HStack(spacing: CurfewSpacing.small) {
            ForEach(ReflectionMood.allCases, id: \.self) { mood in
                Button {
                    draft.values[prompt.id] = .mood(mood)
                } label: {
                    Text(ReflectionFormView.moodLabel(mood))
                        .sundownFont(.button, size: 14)
                        .padding(.horizontal, CurfewSpacing.medium)
                        .padding(.vertical, CurfewSpacing.small)
                        .background(
                            mood == chosen ? CurfewTheme.accentFill : SundownPalette.warmWhite
                                .opacity(0.14),
                            in: Capsule()
                        )
                        .foregroundStyle(SundownPalette.warmWhite)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mood == chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt.text)
    }
}
