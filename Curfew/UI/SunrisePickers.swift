import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// A 1…N rating on the ground: one circle per value, the chosen one ember.
struct SunriseRatingPicker: View {
    let prompt: ReflectionPrompt
    @Bindable var draft: ReflectionDraft
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 52
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                        .overlay {
                            Circle().strokeBorder(
                                value == chosen
                                    ? SundownPalette.warmWhite
                                    : SundownPalette.warmWhite.opacity(0.28),
                                lineWidth: value == chosen ? 2 : 1
                            )
                        }
                        .foregroundStyle(SundownPalette.warmWhite)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(value) out of \(scale)")
                .accessibilityAddTraits(value == chosen ? .isSelected : [])
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: chosen
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt.text)
    }
}

/// A five-point mood pick on the ground.
struct SunriseMoodPicker: View {
    let prompt: ReflectionPrompt
    @Bindable var draft: ReflectionDraft
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chosen: ReflectionMood? = if case .mood(let mood) = draft.values[prompt.id] {
            mood
        } else {
            nil
        }
        HStack(spacing: CurfewSpacing.small) {
            ForEach(ReflectionMood.allCases, id: \.self) { mood in
                let isSelected = mood == chosen
                Button {
                    draft.values[prompt.id] = .mood(mood)
                } label: {
                    HStack(spacing: 4) {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .transition(.opacity)
                        }
                        Text(ReflectionFormView.moodLabel(mood))
                    }
                    .sundownFont(.button, size: 14)
                    .padding(.horizontal, CurfewSpacing.medium)
                    .padding(.vertical, CurfewSpacing.small)
                    .background(
                        isSelected ? CurfewTheme.accentFill : SundownPalette.warmWhite
                            .opacity(0.14),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule().strokeBorder(
                            isSelected
                                ? SundownPalette.warmWhite
                                : SundownPalette.warmWhite.opacity(0.28),
                            lineWidth: isSelected ? 1.5 : 1
                        )
                    }
                    .foregroundStyle(SundownPalette.warmWhite)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: chosen
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt.text)
    }
}
