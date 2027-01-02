import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension SunriseGateView {
    func actions(inline: Bool) -> some View {
        HStack(spacing: CurfewSpacing.large) {
            if !inline {
                answerReminder
                    .transition(.opacity)
                Spacer(minLength: 0)
            }
            if canSkip {
                Button(SunriseVoice.skip) { model.skipSunrisePage() }
                    .buttonStyle(.plain)
                    .sundownFont(.button, size: 15)
                    .foregroundStyle(SundownPalette.supportingText)
                    .transition(.opacity)
                    .accessibilityIdentifier("sunrise-skip")
            }
            primaryButton
        }
        .fixedSize(horizontal: inline, vertical: false)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: canSkip
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isLastPage
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: pageAskedToAnswer
        )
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

    func pressPrimary() {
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

    func textBinding(_ id: UUID) -> Binding<String> {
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
