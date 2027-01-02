import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The override composer's state: progress toward the minimum length, the
/// cooling-off countdown, and whether the hold to confirm is live.
struct OverrideComposerState: Equatable {
    let characters: Int
    let cooldown: Int
    let overridesRemaining: Int
    let minutes: Int
    var minimum = OverrideRequestPolicy.minimumJustificationCharacters
    var voice = VoicePack.standard

    var progress: String {
        voice.overrideProgress(count: min(characters, minimum), minimum: minimum)
    }

    var coolingOff: String? {
        cooldown > 0 ? voice.overrideCoolingOff(seconds: cooldown) : nil
    }

    var canHold: Bool {
        characters >= minimum && cooldown <= 0 && overridesRemaining > 0
    }

    var holdLabel: String {
        voice.overrideHold(minutes: minutes)
    }

    /// Button label showing the active blocker while disabled (`<= 3` words)
    /// so the cooldown feels deliberate rather than stuck.
    var buttonLabel: String {
        if canHold {
            return holdLabel
        }
        if characters < minimum {
            let needed = minimum - characters
            return "\(needed) more chars"
        }
        if cooldown > 0 {
            let mins = cooldown / 60
            let secs = cooldown % 60
            return String(format: "Ready in %d:%02d", mins, secs)
        }
        return holdLabel
    }
}

/// "What can't wait?" The reason, progress toward the minimum, the cooling
/// off, and a hold to confirm with keyboard and VoiceOver paths.
struct OverrideComposer: View {
    var unlockLine: String?
    var glassID: String?
    var glassNamespace: Namespace.ID?
    var appliesPanelSurface = true
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editorFocused: Bool
    @Environment(\.coveringInput) private var coveringInput

    private var voice: VoicePack {
        model.voice
    }

    private var state: OverrideComposerState {
        OverrideComposerState(
            characters: model.overrideReasonDraft
                .trimmingCharacters(in: .whitespacesAndNewlines).count,
            cooldown: Int(ceil(model.overrideCooldownRemaining)),
            overridesRemaining: model.overridesRemaining,
            minutes: model.settings.overrideDurationMinutes,
            voice: voice
        )
    }

    var body: some View {
        @Bindable var model = model
        let state = state
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.medium) {
                Text(voice.overrideQuestion)
                    .sundownFont(.title, size: 20)
                Spacer(minLength: 0)
                if let unlockLine {
                    Label {
                        Text(unlockLine)
                    } icon: {
                        HorizonSymbol.locked.image
                            .font(.system(size: 11, weight: .medium))
                    }
                    .sundownFont(.body, size: 13)
                    .foregroundStyle(SundownPalette.supportingText)
                    .lineLimit(1)
                    .accessibilityIdentifier("override-unlock-line")
                }
            }
            let editorShape = RoundedRectangle(
                cornerRadius: HorizonOpticalMetrics.concentricRadius(
                    outer: 24, inset: CurfewSpacing.large
                ),
                style: .continuous
            )
            TextEditor(text: $model.overrideReasonDraft)
                .foregroundStyle(SundownPalette.warmWhite)
                .sundownFont(.body, size: 15)
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .frame(height: 96)
                .padding(CurfewSpacing.small)
                .background(
                    SundownPalette.warmWhite.opacity(editorFocused ? 0.11 : 0.07),
                    in: editorShape
                )
                .overlay {
                    editorShape.strokeBorder(
                        SundownPalette.warmWhite.opacity(editorFocused ? 0.34 : 0.14),
                        lineWidth: 0.75
                    )
                }
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: editorFocused
                )
                .onChange(of: model.overrideReasonDraft) { model.limitOverrideReasonDraft() }
                .accessibilityLabel(voice.overrideQuestion)
                .accessibilityIdentifier("override-reason")
            HStack(spacing: CurfewSpacing.medium) {
                ProgressView(
                    value: Double(min(state.characters, state.minimum)),
                    total: Double(state.minimum)
                )
                .progressViewStyle(.linear)
                .tint(SundownPalette.warmWhite)
                .frame(width: 96)
                .accessibilityHidden(true)
                Text(state.progress)
                    .monospacedDigit()
                    .accessibilityIdentifier("override-progress")
                Spacer(minLength: 0)
                if let coolingOff = state.coolingOff {
                    Text(coolingOff)
                        .monospacedDigit()
                        .transition(.opacity)
                        .accessibilityIdentifier("override-cooldown")
                }
            }
            .sundownFont(.body, size: 13)
            .foregroundStyle(SundownPalette.supportingText)
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: state.coolingOff != nil
            )
            HStack(spacing: CurfewSpacing.large) {
                HoldToConfirmButton(
                    state.buttonLabel, holdingLabel: voice.overrideHolding, symbol: .override,
                    duration: OverrideRequestPolicy.confirmationHoldSeconds,
                    prominent: state.canHold
                ) {
                    model.confirmOverride()
                }
                .disabled(!state.canHold)
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: state.canHold
                )
                .accessibilityHint("Unlocks for \(state.minutes) minutes.")
                .accessibilityIdentifier("override-hold-confirm")
                Button("Not now") {
                    model.isOverrideComposerVisible = false
                }
                .buttonStyle(.plain)
                .foregroundStyle(SundownPalette.supportingText)
                .keyboardShortcut(.cancelAction)
            }
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .padding(CurfewSpacing.large)
        .frame(maxWidth: 520, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(OptionalNightPanel(
            enabled: appliesPanelSurface, cornerRadius: 24,
            glassID: glassID, glassNamespace: glassNamespace
        ))
        .onAppear { editorFocused = coveringInput?.takesKeyboard ?? true }
        .onChange(of: state.canHold) { wasReady, isReady in
            if !wasReady, isReady {
                CurfewAccessibilityAnnouncer.shared.announce("Hold to unlock is ready.")
            }
        }
        .onKeyboardReturn {
            editorFocused = false
            await Task.yield()
            editorFocused = true
        }
    }
}
