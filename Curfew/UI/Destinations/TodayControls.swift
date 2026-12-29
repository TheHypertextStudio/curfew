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
                    .glassEffectID("more-time", in: actionGlass)
                }
                if presentation.callsItADay {
                    HoldToConfirmButton(
                        voice.callItADay, holdingLabel: voice.keepHolding, symbol: .lastNight,
                        duration: holdDuration, prominent: true, size: size,
                        action: onCallItADay
                    )
                    .glassEffectID("call-it-a-day", in: actionGlass)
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
                    .glassEffectID("turn-on", in: actionGlass)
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

/// The one thing floating over the lower sky in a Liquid Glass pill: a circle
/// to tick with hover editing, or "What is today for?" as a field when the
/// morning has not named one. Long text wraps to two lines.
struct OneThingView: View {
    var oneThing: TodayOneThing?
    var size: CGFloat
    var voice: VoicePack
    var onDone: (Bool) -> Void
    var onSave: (String) -> Bool
    @State private var draft = ""
    @State private var isEditing = false
    @State private var isHovered = false
    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
        let look = HorizonGlassLook.resolve(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        Group {
            if let oneThing, !isEditing {
                readView(oneThing)
            } else {
                editField
            }
        }
        .padding(.horizontal, CurfewSpacing.large)
        .padding(.vertical, CurfewSpacing.medium)
        .background {
            Color.clear.horizonGlassBackground(in: shape, look: look, interactive: true)
        }
        .overlay {
            shape.strokeBorder(
                SundownPalette.warmWhite.opacity(
                    fieldFocused ? 0.42 : (isHovered ? 0.26 : 0.16)
                ),
                lineWidth: 0.75
            )
        }
        .onHover { isHovered = $0 }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion), value: isEditing
        )
    }

    private func readView(_ oneThing: TodayOneThing) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.medium) {
            toggleButton(oneThing)
            if isHovered {
                editButton(for: oneThing)
            }
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion), value: isHovered
        )
    }

    private func toggleButton(_ oneThing: TodayOneThing) -> some View {
        Button { onDone(!oneThing.isDone) } label: {
            HStack(alignment: .firstTextBaseline, spacing: size * 0.48) {
                Image(
                    systemName: oneThing.isDone
                        ? HorizonSymbol.oneThingDone.systemName : HorizonSymbol.oneThing
                        .systemName
                )
                .background {
                    Circle().fill(
                        SundownPalette.warmWhite.opacity(isHovered && !oneThing.isDone ? 0.16 : 0)
                    )
                }
                .contentTransition(.symbolEffect(.replace))
                Text(oneThing.text)
                    .strikethrough(oneThing.isDone)
                    .opacity(oneThing.isDone ? 0.6 : 1)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .sundownFont(.title, size: size)
            .foregroundStyle(SundownPalette.warmWhite)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: oneThing.isDone
        )
        .accessibilityLabel(oneThing.text)
        .accessibilityValue(oneThing.isDone ? "Done" : "Not done")
        .accessibilityHint(oneThing.isDone ? "Marks it not done." : "Marks it done.")
        .accessibilityAction(named: "Edit today's one thing") {
            draft = oneThing.text
            isEditing = true
            fieldFocused = true
        }
    }

    private func editButton(for oneThing: TodayOneThing) -> some View {
        Button {
            draft = oneThing.text
            isEditing = true
            fieldFocused = true
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: max(13, size * 0.72), weight: .medium))
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.76))
                .padding(CurfewSpacing.xSmall)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
        .accessibilityLabel("Edit today's one thing")
    }

    private var editField: some View {
        TextField(
            voice.gateQuestion, text: $draft,
            prompt: Text(voice.gateQuestion)
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.68))
        )
        .textFieldStyle(.plain)
        .focused($fieldFocused)
        .sundownFont(.title, size: size)
        .foregroundStyle(SundownPalette.warmWhite)
        .multilineTextAlignment(.center)
        .onSubmit {
            if onSave(draft) {
                draft = ""
                isEditing = false
            }
        }
        .onExitCommand {
            draft = ""
            isEditing = false
        }
        .frame(maxWidth: 420)
        .accessibilityLabel(voice.gateQuestion)
        .accessibilityHint("Press Return to save it as today's one thing.")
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
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 22)
    }
}
