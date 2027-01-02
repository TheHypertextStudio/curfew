import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The Sunrise gate, laid out on the full-bleed Horizon sky by
/// ``HorizonSceneLayout`` across every preset. The hero slot holds the shared
/// clock and "Morning."; the composer card floats in Liquid Glass with the
/// expandable evening note, the prompt well, and "Start the day".
struct SunriseGateView: View {
    var preview: Preview?
    var clockNamespace: Namespace.ID?
    var safeInsets: HorizonSceneLayout.Insets = .zero

    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.coveringInput) private var coveringInput
    @FocusState private var fieldFocused: Bool
    @Namespace private var noteGlass
    @State private var previewDraft = ReflectionDraft(prompts: [])
    @State private var isNoteExpanded = false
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

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let preset = model.restAppearance.sceneLayout
            let typeScale: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1.6 : 1.0
            let frames = Self.sceneFrames(
                in: size, preset: preset, safeInsets: safeInsets, dynamicTypeScale: typeScale
            )
            let leading = frames.effectivePreset == .editorialLeft
                || frames.effectivePreset == .cornerAnchor
                || frames.effectivePreset == .quietSplit
            ZStack(alignment: .topLeading) {
                hero(leading: leading, size: size)
                    .frame(
                        width: frames.hero.width, height: frames.hero.height,
                        alignment: leading ? .leading : .center
                    )
                    .position(x: frames.hero.midX, y: frames.hero.midY)

                promptContainer
                    .frame(
                        width: frames.panel.width,
                        height: frames.panel.height,
                        alignment: .bottom
                    )
                    .position(x: frames.panel.midX, y: frames.panel.midY)
            }
            .frame(width: size.width, height: size.height)
            .animation(
                CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion),
                value: preset
            )
        }
        .onAppear {
            if let preview, preview.isNoteExpanded {
                isNoteExpanded = true
            }
        }
        .allowsHitTesting(preview == nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sunrise")
        .accessibilityAction(.escape) { model.leaveGate() }
        .accessibilityIdentifier("sunrise-gate")
    }

    private func hero(leading: Bool, size: CGSize) -> some View {
        let sizes = Self.heroSizes(for: size)
        let style = model.restAppearance.clockStyle
        let gap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: sizes.clock, subtitleSize: sizes.headline, style: style
        )
        return VStack(alignment: leading ? .leading : .center, spacing: gap) {
            HorizonClockView(
                date: preview?.date ?? model.currentTime,
                design: style.fontDesign,
                baseFontSize: sizes.clock,
                namespace: clockNamespace,
                reduceMotion: reduceMotion
            )
            .foregroundStyle(SundownPalette.warmWhite.opacity(0.92))
            Text(model.voice.gateHeadline)
                .sundownFont(.display, size: sizes.headline)
                .foregroundStyle(SundownPalette.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityLabel(Self.spokenHeadline(model.voice.gateHeadline))
                .accessibilityAddTraits(.isHeader)
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(leading ? .leading : .center)
    }

    /// Parent wrapper holds `.animation` so SwiftUI animates the `.id(...)`
    /// replacement on every Sunrise page advance (including under Reduce Motion).
    private var promptContainer: some View {
        ground
            .padding(CurfewSpacing.medium)
            .nightPanel(cornerRadius: 24)
            .id(model.sunriseRuntime.pageIndex)
            .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
            .animation(
                CurfewMotion.animation(.pageAdvance, reduceMotion: reduceMotion),
                value: model.sunriseRuntime.pageIndex
            )
            .task(id: model.sunriseRuntime.pageIndex) {
                guard preview == nil else { return }
                let pageIndex = model.sunriseRuntime.pageIndex
                let total = max(1, model.sunriseRuntime.pages.count)
                if let prompt = page?.prompt {
                    CurfewAccessibilityAnnouncer.shared.announce(
                        "Page \(pageIndex + 1) of \(total). \(prompt.text)"
                    )
                }
                if pageIndex > 0 {
                    // Window is already key after page 1; focus immediately so
                    // fast typists never lose keystrokes.
                    if coveringInput?.takesKeyboard ?? true {
                        fieldFocused = true
                    }
                } else {
                    try? await Task.sleep(for: .milliseconds(150))
                    if coveringInput?.takesKeyboard ?? true {
                        fieldFocused = true
                    }
                }
            }
            .onKeyboardReturn {
                guard preview == nil else { return }
                await refocusField()
            }
    }

    private var ground: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            if let eveningNote = page?.eveningNote {
                SunriseEveningNoteCard(
                    note: eveningNote,
                    now: model.currentTime,
                    canApplyToPrompt: page?.prompt?.kind == .text,
                    glassNamespace: noteGlass,
                    isExpanded: $isNoteExpanded,
                    onUseToday: useNoteForToday,
                    onClose: {
                        isNoteExpanded = false
                        Task { await refocusField() }
                    }
                )
                if !isNoteExpanded {
                    Rectangle()
                        .fill(SundownPalette.warmWhite.opacity(0.14))
                        .frame(height: 0.5)
                        .accessibilityHidden(true)
                }
            }
            if !isNoteExpanded {
                if page?.isDailyPlan == true {
                    SunriseDailyPlanView(
                        isPreview: preview != nil,
                        isRequired: page?.isRequired == true
                    ) {
                        actions(inline: false)
                    }
                } else if let prompt = page?.prompt {
                    promptBody(prompt)
                } else {
                    actions(inline: false)
                }
            }
        }
    }

    private func useNoteForToday(_ text: String) {
        if let prompt = page?.prompt, prompt.kind == .text {
            draft.values[prompt.id] = .text(text)
        }
        isNoteExpanded = false
        Task { await refocusField() }
    }
}

extension SunriseGateView {
    @ViewBuilder
    private func promptBody(_ prompt: ReflectionPrompt) -> some View {
        switch prompt.kind {
        case .text:
            VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
                answerField(prompt)
                actions(inline: false)
            }
            .overlay(alignment: .bottomLeading) { answerReminder(prompt) }
        case .rating, .mood:
            Text(prompt.text)
                .sundownFont(.title, size: 28)
                .foregroundStyle(SundownPalette.warmWhite)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
                Group {
                    if prompt.kind == .rating {
                        SunriseRatingPicker(prompt: prompt, draft: draft)
                    } else {
                        SunriseMoodPicker(prompt: prompt, draft: draft)
                    }
                }
                .coveringControl()
                actions(inline: false)
            }
            .overlay(alignment: .bottomLeading) { answerReminder(prompt) }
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
        let fieldShape = RoundedRectangle(
            cornerRadius: HorizonOpticalMetrics.concentricRadius(outer: 24, inset: 16),
            style: .continuous
        )
        return TextField(
            "", text: textBinding(prompt.id),
            prompt: Text(prompt.text).foregroundStyle(SundownPalette.warmWhite.opacity(0.56))
        )
        .textFieldStyle(.plain)
        .sundownFont(.title, size: 28)
        .foregroundStyle(SundownPalette.warmWhite)
        .focused($fieldFocused)
        .onSubmit { pressPrimary() }
        .padding(.horizontal, CurfewSpacing.small)
        .padding(.vertical, CurfewSpacing.small)
        .background(
            SundownPalette.warmWhite.opacity(fieldFocused ? 0.09 : 0.04),
            in: fieldShape
        )
        .overlay {
            if fieldFocused {
                fieldShape.strokeBorder(SundownPalette.warmWhite.opacity(0.28), lineWidth: 0.75)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: fieldFocused
        )
        .accessibilityLabel(prompt.text)
        .accessibilityIdentifier("sunrise-answer")
        .coveringControl()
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
        Button(action: pressPrimary) {
            primaryLabel
                .sundownFont(.button, size: 15)
                .foregroundStyle(
                    SundownPalette.warmWhite.opacity(canAdvance ? 1.0 : 0.62)
                )
                .padding(.horizontal, CurfewSpacing.large)
                .padding(.vertical, CurfewSpacing.small)
                .background {
                    if canAdvance {
                        Capsule().fill(SundownPalette.emberDeep)
                    } else {
                        Capsule()
                            .fill(SundownPalette.warmWhite.opacity(0.08))
                            .overlay {
                                Capsule().strokeBorder(
                                    SundownPalette.warmWhite.opacity(0.36), lineWidth: 1
                                )
                            }
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .clipShape(Capsule())
        .keyboardShortcut(canAdvance ? .defaultAction : nil)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: canAdvance
        )
        .accessibilityLabel(isLastPage ? model.voice.gateAction : SunriseVoice.next)
        .accessibilityHint(canAdvance ? "" : "Answer the question first.")
        .accessibilityIdentifier("sunrise-start")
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
