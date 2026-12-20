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
        let size = CGSize(width: compact ? 360 : 420, height: compact ? 84 : 132)
        let shape = RoundedRectangle(cornerRadius: GettingStartedLayout.panelRadius)
        // Keep the accessibility element on a plain frame sibling so the scaled
        // form's unclipped height never inflates AX bounds over the action row.
        ZStack(alignment: .top) {
            shape
                .fill(SundownPalette.nightSky.opacity(0.55))
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .top) { previewContent(size: size) }
                .clipShape(shape)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.75),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
            Color.clear
                .frame(width: size.width, height: size.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    prompts.isEmpty ? offLine : prompts.map(\.text).joined(separator: ", ")
                )
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func previewContent(size: CGSize) -> some View {
        let scale = compact ? 0.5 : 0.6
        if prompts.isEmpty {
            Text(offLine)
                .sundownFont(.body, size: metrics.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ReflectionFormView(
                draft: ReflectionDraft(prompts: prompts),
                submitLabel: submitLabel,
                usesSolidPanels: false,
                onSubmit: { _ in },
                onSkip: {}
            )
            .id(prompts.map(\.id))
            .frame(width: size.width / scale, alignment: .top)
            .scaleEffect(scale, anchor: .top)
            .padding(.top, GettingStartedLayout.spacing16)
            .disabled(true)
            .accessibilityHidden(true)
        }
    }
}
