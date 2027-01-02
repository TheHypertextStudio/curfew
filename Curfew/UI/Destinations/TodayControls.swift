import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The two Today actions in one glass container, or the single "Turn on
/// Curfew" when Curfew is off.
struct TodayActions: View {
    var presentation: TodayPresentation
    var voice: VoicePack
    var holdDuration: TimeInterval
    var stacked: Bool
    var size = HoldToConfirmButton.Size.regular
    var onTurnOn: () -> Void
    var onMoreTime: () -> Void
    var onCallItADay: () -> Void
    @Environment(\.horizonButtonFillsWidth) private var fillsWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var actionGlass

    var body: some View {
        let spacing = size == .compact ? CurfewSpacing.small : CurfewSpacing.medium
        GlassEffectContainer(spacing: max(spacing, CurfewSpacing.large)) {
            let layout = stacked
                ? AnyLayout(VStackLayout(spacing: CurfewSpacing.small))
                : AnyLayout(HStackLayout(spacing: spacing))
            layout {
                if let moreTime = presentation.moreTime {
                    MoreTimeButton(
                        moreTime: moreTime, voice: voice, holdDuration: holdDuration,
                        size: size, action: onMoreTime
                    )
                    .modifier(OptionalGlassEffectID(
                        id: "more-time", namespace: actionGlass, active: !reduceMotion
                    ))
                }
                if presentation.callsItADay {
                    HoldToConfirmButton(
                        voice.callItADay, holdingLabel: voice.keepHolding, symbol: .lastNight,
                        duration: holdDuration, prominent: true, size: size,
                        action: onCallItADay
                    )
                    .modifier(OptionalGlassEffectID(
                        id: "call-it-a-day", namespace: actionGlass, active: !reduceMotion
                    ))
                    .accessibilityHint("Locks this Mac now, until the scheduled unlock.")
                }
                if presentation.offersTurnOn {
                    Button(action: onTurnOn) {
                        // The system glass style sets its own label weight;
                        // name the button role so it matches the hold buttons.
                        Text(voice.turnOn)
                            .sundownFont(.button, size: size.fontSize)
                            .frame(maxWidth: fillsWidth ? .infinity : nil)
                            .padding(.horizontal, size == .regular ? CurfewSpacing.small : 0)
                            .padding(.vertical, size == .regular ? CurfewSpacing.small : 0)
                    }
                    .buttonStyle(
                        size == .regular ? .horizonGlassProminent :
                            .horizonGlassProminentCompact
                    )
                    .modifier(OptionalGlassEffectID(
                        id: "turn-on", namespace: actionGlass, active: !reduceMotion
                    ))
                    .transition(.opacity)
                }
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.moreTime
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.callsItADay
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.offersTurnOn
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: stacked
        )
    }
}

/// "15 more minutes": hold to confirm. The count of extensions left shows
/// only while holding; "Added" confirms; with none left it says so and does
/// nothing.
struct MoreTimeButton: View {
    var moreTime: TodayPresentation.MoreTime
    var voice: VoicePack
    var holdDuration: TimeInterval
    var size = HoldToConfirmButton.Size.regular
    var action: () -> Void
    @State private var justAdded = false

    var body: some View {
        switch moreTime {
        case .available(let left, let minutes):
            HoldToConfirmButton(
                justAdded ? voice.added : voice.moreTime(minutes: minutes),
                holdingLabel: voice.holdingWithRemaining(left),
                symbol: .moreTime, duration: holdDuration, size: size
            ) {
                action()
                justAdded = true
            }
            .accessibilityHint("Moves curfew \(minutes) minutes later. \(left) left this week.")
            .task(id: justAdded) {
                guard justAdded else { return }
                try? await Task.sleep(for: .seconds(1.6))
                justAdded = false
            }
        case .exhausted:
            HoldToConfirmButton(
                voice.noExtensionsLeft, holdingLabel: voice.noExtensionsLeft,
                symbol: .moreTime, duration: holdDuration, size: size
            ) {}
                .disabled(true)
        }
    }
}

/// The Accessibility health banner floating in Liquid Glass over the top of Today.
struct TodayHealthBanner: View {
    var showWarning: Bool
    var showGranted: Bool
    var onResolve: () -> Void

    var body: some View {
        Group {
            if showGranted {
                HStack(spacing: 11) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SundownPalette.glow)
                    Text("Accessibility access granted.")
                        .font(SundownType.body(14))
                        .foregroundStyle(SundownPalette.warmWhite)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .horizonGlassPanel(cornerRadius: CurfewRadius.panel)
                .overlay {
                    RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
                        .strokeBorder(SundownPalette.glow.opacity(0.45), lineWidth: 1)
                }
                .transition(.opacity)
            } else if showWarning {
                HStack(spacing: 11) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SundownPalette.glow)
                    Text(
                        "Curfew needs Accessibility access to block bypass shortcuts "
                            + "during lockout."
                    )
                    .font(SundownType.body(14))
                    .foregroundStyle(SundownPalette.warmWhite)
                    Spacer(minLength: 12)
                    Button("Grant Access", action: onResolve)
                        .buttonStyle(.plain)
                        .font(SundownType.title(14))
                        .foregroundStyle(SundownPalette.glow)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .horizonGlassPanel(cornerRadius: CurfewRadius.panel)
                .overlay {
                    RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
                        .strokeBorder(SundownPalette.glow.opacity(0.55), lineWidth: 1)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 22)
    }
}

private struct OptionalGlassEffectID: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}
