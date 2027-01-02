import CurfewKit
import SwiftUI

/// Today's one thing in the menu bar card: a check circle and the goal, or
/// the "What is today for?" field when the morning has not named one. The
/// circle sits on the card's leading edge, as a checkbox row does.
struct MenuOneThingRow: View {
    var oneThing: TodayOneThing?
    var voice: VoicePack
    var size: CGFloat
    var onDone: (Bool) -> Void
    var onSave: (String) -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var isHovering = false

    var body: some View {
        content
            .sundownFont(.body, size: size)
            .foregroundStyle(SundownPalette.warmWhite)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        if let oneThing {
            Button { onDone(!oneThing.isDone) } label: {
                HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.small) {
                    Image(
                        systemName: oneThing.isDone
                            ? HorizonSymbol.oneThingDone.systemName
                            : HorizonSymbol.oneThing.systemName
                    )
                    // The circle is the control; it brightens under the
                    // pointer the way a checkbox does.
                    .opacity(isHovering || oneThing.isDone ? 1 : 0.75)
                    .contentTransition(.symbolEffect(.replace))
                    Text(oneThing.text)
                        .strikethrough(oneThing.isDone)
                        .opacity(oneThing.isDone ? 0.6 : 1)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDimButtonStyle())
            .onHover { isHovering = $0 }
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: isHovering
            )
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: oneThing.isDone
            )
            .accessibilityLabel(oneThing.text)
            .accessibilityValue(oneThing.isDone ? "Done" : "Not done")
            .accessibilityHint(oneThing.isDone ? "Marks it not done." : "Marks it done.")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.small) {
                Image(systemName: "circle.dashed")
                    .opacity(0.75)
                TextField(
                    voice.gateQuestion, text: $draft,
                    prompt: Text(voice.gateQuestion)
                        .foregroundStyle(SundownPalette.warmWhite.opacity(0.75))
                )
                .textFieldStyle(.plain)
                .onSubmit {
                    if onSave(draft) {
                        draft = ""
                    }
                }
                .accessibilityLabel(voice.gateQuestion)
                .accessibilityHint("Press Return to save it as today's one thing.")
            }
        }
    }
}

/// Dims the row's label while pressed.
private struct PressDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
