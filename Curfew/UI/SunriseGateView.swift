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

    @Environment(CurfewAppModel.self) var model
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.coveringInput) private var coveringInput
    @FocusState private var fieldFocused: Bool
    @State private var previewDraft = ReflectionDraft(prompts: [])
    @State private var isNoteExpanded = false
    /// The page whose main button was pressed before its required answer.
    @State var pageAskedToAnswer: Int?

    private var page: SunriseGatePage? {
        preview.map(\.page) ?? model.currentSunrisePage
    }

    var draft: ReflectionDraft {
        preview == nil ? model.reflectionState.morningDraft : previewDraft
    }

    var canSkip: Bool {
        guard let preview else { return model.canSkipSunrisePage }
        return preview.page?.prompt != nil && preview.page?.isRequired == false
    }

    var canAdvance: Bool {
        guard let preview else { return model.canAdvanceSunrise }
        return preview.page?.canAdvance(with: nil) ?? true
    }

    var isLastPage: Bool {
        preview?.isLastPage ?? model.isLastSunrisePage
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let preset = model.restAppearance.sceneLayout
            let typeScale = LockoutScreenView.effectiveTypeScale(for: dynamicTypeSize)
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

    /// Keeps one stable Liquid Glass card outside `.id(pageIndex)` so page
    /// advances crossfade inner content inside the same container.
    private var promptContainer: some View {
        ZStack {
            ground
                .id(model.sunriseRuntime.pageIndex)
                .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
        }
        .animation(
            CurfewMotion.animation(.pageAdvance, reduceMotion: reduceMotion),
            value: model.sunriseRuntime.pageIndex
        )
        .padding(CurfewSpacing.medium)
        .nightPanel(cornerRadius: 24)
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
                    isExpanded: $isNoteExpanded,
                    onUseToday: useNoteForToday,
                    onClose: {
                        withAnimation(
                            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion)
                        ) {
                            isNoteExpanded = false
                        }
                        Task { await refocusField() }
                    }
                )
                if !isNoteExpanded {
                    Rectangle()
                        .fill(SundownPalette.warmWhite.opacity(0.14))
                        .frame(height: 0.5)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            if !isNoteExpanded {
                Group {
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
                .transition(.opacity)
            }
        }
        .animation(
            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion),
            value: isNoteExpanded
        )
    }

    private func useNoteForToday(_ text: String) {
        if let prompt = page?.prompt, prompt.kind == .text {
            draft.values[prompt.id] = .text(text)
        }
        withAnimation(CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion)) {
            isNoteExpanded = false
        }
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
    func askForAnswer() {
        withAnimation(CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion)) {
            pageAskedToAnswer = model.sunriseRuntime.pageIndex
        }
        AccessibilityNotification.Announcement(Self.reminder(for: page?.prompt)).post()
        Task { await refocusField() }
    }

    private static func reminder(for prompt: ReflectionPrompt?) -> String {
        prompt?.kind == .text ? SunriseVoice.typeFirst : SunriseVoice.pickFirst
    }

    /// Under the answer, on the main button's line. The button is taller, so
    /// showing it moves nothing.
    @ViewBuilder var answerReminder: some View {
        if let prompt = page?.prompt, !canAdvance,
           pageAskedToAnswer == model.sunriseRuntime.pageIndex {
            Text(Self.reminder(for: prompt))
                .sundownFont(.strong, size: 17)
                .foregroundStyle(SundownPalette.warmWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("sunrise-reminder")
        }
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
}
