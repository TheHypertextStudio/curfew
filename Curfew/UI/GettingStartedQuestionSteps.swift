import AppKit
import CurfewKit
import SwiftUI

// MARK: Questions

/// A row of preset chips, one chosen. A person's own set chooses none.
struct GettingStartedPresetChips: View {
    let presets: [ReflectionPreset]
    let selected: ReflectionPreset?
    let choose: (ReflectionPreset) -> Void

    var body: some View {
        HStack(spacing: GettingStartedLayout.spacing8) {
            ForEach(presets) { preset in
                Toggle(isOn: Binding(
                    get: { selected?.id == preset.id },
                    set: { isOn in if isOn { choose(preset) } }
                )) {
                    Text(preset.label).padding(.horizontal, GettingStartedLayout.spacing8)
                }
                .toggleStyle(GettingStartedChipStyle())
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Questions")
    }
}

/// The end of the day: the presets, then the real reflection form as it will
/// look at curfew, small and still.
struct GettingStartedReflectionContent: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics

    private var prompts: [ReflectionPrompt] {
        model.reflectionConfiguration.eveningEnabled
            ? model.reflectionConfiguration.eveningPrompts : []
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing16) {
            GettingStartedPresetChips(
                presets: ReflectionPreset.evening,
                selected: model.reflectionPreset(for: .evening)
            ) { preset in
                withAnimation(.snappy(duration: 0.3)) {
                    model.applyReflectionPreset(preset, gate: .evening)
                }
            }
            GettingStartedQuestionsPreview(
                prompts: prompts, offLine: GettingStartedCopy.reflectionOffLine,
                submitLabel: "Save and close"
            )
        }
    }
}

/// When the day starts: the time or times this Mac opens, then the morning
/// presets and the questions they ask.
struct GettingStartedSunriseContent: View {
    @Binding var draft: SetupScheduleDraft
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.setupMetrics) private var metrics

    private var prompts: [ReflectionPrompt] {
        model.reflectionConfiguration.morningEnabled
            ? model.reflectionConfiguration.morningPrompts : []
    }

    var body: some View {
        VStack(spacing: GettingStartedLayout.spacing12) {
            GettingStartedTimePair(
                draft: $draft, weekdayField: .unlock, weekendField: .weekendUnlock,
                label: GettingStartedCopy.unlockLabel,
                weekdayLabel: GettingStartedCopy.weekdayMorningsLabel,
                weekendLabel: GettingStartedCopy.weekendMorningsLabel,
                scale: 0.7
            )
            GettingStartedPresetChips(
                presets: ReflectionPreset.morning,
                selected: model.reflectionPreset(for: .morning)
            ) { preset in
                withAnimation(.snappy(duration: 0.3)) {
                    model.applyReflectionPreset(preset, gate: .morning)
                }
            }
            GettingStartedQuestionsPreview(
                prompts: prompts, offLine: GettingStartedCopy.sunriseOffLine,
                submitLabel: SunriseVoice.startTheDay, compact: true
            )
        }
    }
}

/// The questions on a dark panel, drawn by the same form the lock uses, so
/// what is shown here is what curfew shows. It never takes focus or input.
struct GettingStartedQuestionsPreview: View {
    let prompts: [ReflectionPrompt]
    let offLine: String
    let submitLabel: String
    var compact = false
    @Environment(\.setupMetrics) private var metrics

    var body: some View {
        let scale = compact ? 0.5 : 0.6
        let size = CGSize(width: compact ? 360 : 420, height: compact ? 84 : 132)
        ZStack(alignment: .top) {
            if prompts.isEmpty {
                Text(offLine)
                    .sundownFont(.body, size: metrics.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ReflectionFormView(
                    draft: ReflectionDraft(prompts: prompts),
                    submitLabel: submitLabel,
                    usesSolidPanels: false,
                    isPreview: true,
                    onSubmit: { _ in },
                    onSkip: {}
                )
                .id(prompts.map(\.id))
                .padding(.top, GettingStartedLayout.spacing16)
                .frame(width: size.width / scale, height: size.height / scale, alignment: .top)
                .clipped()
                .scaleEffect(scale, anchor: .top)
                .frame(width: size.width, height: size.height, alignment: .top)
                .disabled(true)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
        .mask {
            LinearGradient(
                stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom
            )
        }
        .background(
            SundownPalette.nightSky.opacity(0.55),
            in: RoundedRectangle(cornerRadius: GettingStartedLayout.panelRadius)
        )
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(prompts.isEmpty ? offLine : prompts.map(\.text).joined(separator: ", "))
    }
}
