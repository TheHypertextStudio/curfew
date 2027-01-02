import CurfewAtmosphere
import CurfewKit
import SwiftUI

extension EnvironmentValues {
    /// Draws the notice as if the pointer were over it, so snapshots can
    /// show the hover state without a pointer.
    @Entry var warningNoticeShowsHover = false
}

/// The notice: the sunset symbol, the time to curfew with what it counts
/// to, the stage line, and what the person can do about it. Over the last
/// five minutes the panel follows the sky as the sun sets, from the
/// palette's dusk plum through violet into the lock's night, darkening with
/// the screen's dim a little each second, so it never changes color in a
/// step and ends in the color of the lock that replaces it. The panel is
/// opaque rather than glass: glass re-samples whatever is behind the
/// window, which flashes the previous desktop during a Space switch.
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
    @Environment(\.warningNoticeShowsHover) private var showsHover
    @State private var pointerIsOver = false

    /// The countdown's line height. The symbol centers on it, so the two
    /// share one optical line.
    private static let headerLine: CGFloat = 36

    /// The system close button's drawn size in a small glass circle.
    static let closeDiameter: CGFloat = 17

    /// The close button's inset from the top and trailing edges, so the
    /// button is concentric with the panel's corner and the gap around it is
    /// even. Concentricity wins over the spacing scale here.
    static let closeInset = CurfewRadius.panel - closeDiameter / 2

    private static let text = SundownPalette.warmWhite

    var body: some View {
        Group {
            if let fixedNow = now ?? state.pinnedNow {
                let remaining = state.curfew.map { $0.timeIntervalSince(fixedNow) } ?? 0
                content(
                    seconds: Int(remaining.rounded(.up)),
                    dusk: WarningDusk.progress(secondsRemaining: remaining)
                )
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = state.curfew.map { $0.timeIntervalSince(context.date) } ?? 0
                    content(
                        seconds: Int(remaining.rounded(.up)),
                        dusk: WarningDusk.progress(secondsRemaining: remaining)
                    )
                }
            }
        }
        .onChange(of: isAttended) { _, attended in
            state.onAttentionChange(attended)
        }
    }

    /// The panel's color at `dusk`. It walks the palette's own dusk sky
    /// downward, plum then violet, into the solid night the lock's panels
    /// use. A straight mix of plum and navy passes through a dull gray;
    /// neighbouring sky stops are close enough to blend cleanly.
    static func panelFill(dusk: Double, palette: HorizonPalette) -> Color {
        let sky = palette.dusk.count > 2 ? [palette.dusk[2], palette.dusk[1]] : []
        let night = HorizonGlassLook.solidFill(palette)
        let stops = sky.map(SundownPalette.sky) + [night]
        guard stops.count > 1 else { return night }
        let position = min(max(dusk, 0), 1) * Double(stops.count - 1)
        let index = min(Int(position), stops.count - 2)
        return stops[index].mix(with: stops[index + 1], by: position - Double(index))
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

    private var isHovered: Bool {
        pointerIsOver || showsHover
    }

    private var isAttended: Bool {
        isHovered || activeState == .key
    }

    private var isDismissible: Bool {
        WarningNoticeVisibility.isDismissible(state.stage)
    }

    /// How far the button reaches past the panel's 16 pt padding, plus the
    /// 8 pt gap between related items on one line.
    private var closeClearance: CGFloat {
        let reach = Self.closeInset + Self.closeDiameter - CurfewSpacing.large
        return reach + CurfewSpacing.small
    }

    private func content(seconds: Int, dusk: Double) -> some View {
        noticeBody(seconds: seconds)
            .foregroundStyle(Self.text)
            .padding(CurfewSpacing.large)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background { panel(dusk: dusk) }
            .overlay(alignment: .topTrailing) {
                if isDismissible {
                    Self.closeButton(action: state.onDismiss)
                        .padding(Self.closeInset)
                        .transition(.opacity)
                }
            }
            .contentShape(panelShape)
            .onTapGesture(perform: state.onOpen)
            .onHover { pointerIsOver = $0 }
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: isHovered
            )
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: state.stage
            )
            .environment(\.horizonPalette, state.palette)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open Curfew", state.onOpen)
            .accessibilityIdentifier("early-warning-notice")
    }

    private func noticeBody(seconds: Int) -> some View {
        HStack(alignment: .top, spacing: CurfewSpacing.medium) {
            HorizonSymbol.curfew.image
                .sundownFont(.title, size: 22)
                .frame(height: Self.headerLine)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CurfewSpacing.xSmall) {
                countdownRow(seconds: seconds)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Keeps the label clear of the close button in the corner.
                    .padding(.trailing, isDismissible ? closeClearance : 0)
                if let line = state.voice.stageLine(state.stage) {
                    Text(line)
                        .sundownFont(.strong, size: 13)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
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
                    .help("Press and hold")
                    .transition(.opacity)
                }
            }
        }
    }

    static func closeButton(action: @escaping () -> Void) -> some View {
        Button(role: .close, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("warning-dismiss")
    }

    private func countdownRow(seconds: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CurfewSpacing.small) {
            Text(WarningNoticeContent.countdown(secondsRemaining: seconds))
                .sundownFont(.display, size: 30)
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(
                    CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                    value: seconds
                )
                .accessibilityLabel(WarningNoticeContent.spokenCountdown(secondsRemaining: seconds))
                .accessibilityIdentifier("warning-countdown")
            Text(WarningNoticeContent.countdownLabel)
                .sundownFont(.title, size: 17)
                .foregroundStyle(Self.text.opacity(0.82))
                .lineLimit(1)
                .accessibilityHidden(true)
        }
    }

    /// Pointing at the panel firms its edge; the fill belongs to the dusk.
    private func panel(dusk: Double) -> some View {
        panelShape
            .fill(Self.panelFill(dusk: dusk, palette: state.palette))
            .animation(
                CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
                value: dusk
            )
            .overlay {
                panelShape.strokeBorder(Self.text.opacity(borderOpacity), lineWidth: 1)
            }
    }

    private var borderOpacity: Double {
        if contrast == .increased {
            return 0.7
        }
        return isHovered ? 0.28 : 0.12
    }

    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
    }
}
