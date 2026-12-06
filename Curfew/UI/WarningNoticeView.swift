import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension EnvironmentValues {
    /// Draws the notice as if the pointer were over it and its close button,
    /// so snapshots can show the hover state without a pointer.
    @Entry var warningNoticeShowsHover = false
}

/// The notice: the sunset symbol, the countdown with what it counts to, the
/// stage line, and what the person can do about it. The panel is opaque
/// rather than glass: glass re-samples whatever is behind the window, which
/// flashes the previous desktop during a Space switch. The countdown updates
/// itself each second; the window never rebuilds.
///
/// Clicking the panel opens Curfew, as clicking a notification opens its
/// app. Pointing at it, or working in it from the keyboard, holds an early
/// notice on screen.
struct WarningNoticeView: View {
    let state: WarningNoticeState
    var now: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.controlActiveState) private var activeState
    @State private var pointerIsOver = false
    @Environment(\.warningNoticeShowsHover) private var showsHover

    private var isHovered: Bool {
        pointerIsOver || showsHover
    }

    /// The countdown's line height. The symbol centers on it, so the two
    /// share one optical line.
    private static let headerLine: CGFloat = 36

    /// The close button's inset from the top and trailing edges. With its
    /// radius this equals the panel's corner radius, so the button is
    /// concentric with the corner and the gap around it is even.
    static let closeInset = CurfewSpacing.small

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let date = now ?? state.pinnedNow ?? context.date
            let seconds = state.curfew.map { Int($0.timeIntervalSince(date).rounded(.up)) } ?? 0
            content(seconds: seconds)
        }
        .onChange(of: isAttended) { _, attended in
            state.onAttentionChange(attended)
        }
    }

    private var isAttended: Bool {
        isHovered || activeState == .key
    }

    /// The panel is the solid glass stand-in, so a plain glass button on it
    /// would draw in the panel's own color under Reduce Transparency and
    /// vanish. The buttons stand one night stop lighter instead.
    static func raised(_ palette: HorizonPalette) -> HorizonPalette {
        var raised = palette
        if raised.night.count > 2 {
            raised.night[1] = raised.night[2]
        }
        return raised
    }

    private var isDismissible: Bool {
        WarningNoticeVisibility.isDismissible(state.stage)
    }

    /// How far the button reaches past the panel's 16 pt padding, plus the
    /// 8 pt gap between related items on one line.
    private var closeClearance: CGFloat {
        let reach = Self.closeInset + NoticeCloseButtonStyle.diameter - CurfewSpacing.large
        return reach + CurfewSpacing.small
    }

    private var tone: WarningNoticeTone {
        WarningNoticeTone(state.stage)
    }

    private func content(seconds: Int) -> some View {
        HStack(alignment: .top, spacing: CurfewSpacing.medium) {
            HorizonSymbol.curfew.image
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(tone.accent ?? tone.text)
                .frame(height: Self.headerLine)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CurfewSpacing.xSmall) {
                countdownRow(seconds: seconds)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Keeps the label clear of the close button in the corner.
                    .padding(.trailing, isDismissible ? closeClearance : 0)
                if let line = state.voice.stageLine(state.stage) {
                    Text(line)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tone.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let actions = state.actions {
                    TodayActions(
                        presentation: actions, voice: state.voice,
                        holdDuration: state.holdDuration, stacked: false, size: .compact,
                        onTurnOn: {}, onMoreTime: state.onMoreTime,
                        onCallItADay: state.onCallItADay
                    )
                    // With the stack's 4 pt, the line and the buttons sit 12 pt
                    // apart: the in-panel row gap.
                    .padding(.top, CurfewSpacing.small)
                    .environment(\.horizonPalette, Self.raised(state.palette))
                }
            }
        }
        .foregroundStyle(tone.text)
        .padding(CurfewSpacing.large)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background { panel }
        .overlay(alignment: .topTrailing) {
            if isDismissible {
                closeButton.padding(Self.closeInset)
            }
        }
        .contentShape(panelShape)
        .onTapGesture(perform: state.onOpen)
        .onHover { pointerIsOver = $0 }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: tone)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .environment(\.horizonPalette, state.palette)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open Curfew", state.onOpen)
        .accessibilityIdentifier("early-warning-notice")
    }

    private var closeButton: some View {
        Button(action: state.onDismiss) {
            Image(systemName: "xmark")
        }
        .buttonStyle(NoticeCloseButtonStyle(ink: tone.text))
        .keyboardShortcut(.cancelAction)
        .help("Dismiss")
        .accessibilityLabel("Dismiss")
        .accessibilityIdentifier("warning-dismiss")
    }

    private func countdownRow(seconds: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.small) {
            Text(WarningNoticeContent.countdown(secondsRemaining: seconds))
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tone.accent ?? tone.text)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: seconds)
                .accessibilityLabel(WarningNoticeContent.spokenCountdown(secondsRemaining: seconds))
                .accessibilityIdentifier("warning-countdown")
            Text(WarningNoticeContent.countdownLabel(curfew: state.curfew, voice: state.voice))
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(tone.supportingText)
                .lineLimit(1)
                .accessibilityHidden(true)
        }
    }

    /// Pointing at the panel lifts it a step toward its text color: the
    /// fill lightens and the edge firms, as a notification banner does.
    private var panel: some View {
        panelShape
            .fill(panelFill)
            .overlay {
                panelShape.fill(tone.text.opacity(isHovered ? 0.04 : 0))
            }
            .overlay {
                panelShape.strokeBorder(
                    tone.text.opacity(borderOpacity),
                    lineWidth: tone.invertedFill == nil ? 1 : 1.5
                )
            }
    }

    private var borderOpacity: Double {
        if contrast == .increased {
            return 0.7
        }
        return tone.borderOpacity + (isHovered ? 0.12 : 0)
    }

    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
    }

    private var panelFill: Color {
        tone.invertedFill ?? HorizonGlassLook.solidFill(state.palette)
    }
}

/// The notice's close button: a small round button that brightens under the
/// pointer, dims and shrinks a little while pressed, and shows the system
/// focus ring from the keyboard.
struct NoticeCloseButtonStyle: ButtonStyle {
    var ink: Color

    static let diameter: CGFloat = 24

    static func fillOpacity(isHovered: Bool, isPressed: Bool) -> Double {
        if isPressed {
            return 0.30
        }
        return isHovered ? 0.20 : 0.10
    }

    static func scale(isPressed: Bool) -> CGFloat {
        isPressed ? 0.9 : 1
    }

    func makeBody(configuration: Configuration) -> some View {
        CloseBody(configuration: configuration, ink: ink)
    }

    private struct CloseBody: View {
        let configuration: Configuration
        let ink: Color
        @State private var pointerIsOver = false
        @Environment(\.warningNoticeShowsHover) private var showsHover
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private var isHovered: Bool {
            pointerIsOver || showsHover
        }

        var body: some View {
            configuration.label
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ink.opacity(isHovered || configuration.isPressed ? 1 : 0.78))
                .frame(width: diameter, height: diameter)
                .background(
                    ink.opacity(fillOpacity(
                        isHovered: isHovered, isPressed: configuration.isPressed
                    )),
                    in: Circle()
                )
                .scaleEffect(reduceMotion ? 1 : scale(isPressed: configuration.isPressed))
                .contentShape(Circle())
                .onHover { pointerIsOver = $0 }
                .pointerStyle(.link)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed
                )
        }
    }
}
