import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The notice: the sunset symbol, the countdown with what it counts to, the
/// stage line, and a native Dismiss button on the stages that allow it. The
/// panel is opaque rather than glass: glass re-samples whatever is behind the
/// window, which flashes the previous desktop during a Space switch. The
/// countdown updates itself each second; the window never rebuilds.
struct WarningNoticeView: View {
    let state: WarningNoticeState
    var now: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// Whether the inline extension button appears alongside Dismiss.
    static func showsInlineExtension(for state: WarningNoticeState) -> Bool {
        WarningNoticeVisibility.isDismissible(state.stage)
            && state.canRequestExtension && !state.extensionRequestTitle.isEmpty
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let date = now ?? state.pinnedNow ?? context.date
            let seconds = state.curfew.map { Int($0.timeIntervalSince(date).rounded(.up)) }
                ?? state.fallbackSeconds
            content(seconds: seconds)
        }
    }

    private func content(seconds: Int) -> some View {
        let tone = WarningNoticeTone(state.stage)
        let shape = RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
        let fill = tone.invertedFill ?? HorizonGlassLook.solidFill(state.palette)
        return HStack(alignment: .center, spacing: CurfewSpacing.medium) {
            HorizonSymbol.curfew.image.font(.system(size: 22, weight: .medium))
                .foregroundStyle(tone.accent ?? tone.text).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CurfewSpacing.xSmall) {
                countdownRow(seconds: seconds, tone: tone)
                if let line = state.voice.stageLine(state.stage) {
                    Text(line).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tone.text).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if WarningNoticeVisibility.isDismissible(state.stage) {
                trailingActions
            }
        }
        .foregroundStyle(tone.text)
        .padding(.horizontal, CurfewSpacing.large).padding(.vertical, CurfewSpacing.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(fill, in: shape)
        .overlay {
            shape.strokeBorder(
                tone.text.opacity(contrast == .increased ? 0.7 : tone.borderOpacity),
                lineWidth: tone.invertedFill == nil ? 1 : 1.5
            )
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: tone)
        .environment(\.horizonPalette, state.palette)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("early-warning-notice")
    }

    private func countdownRow(seconds: Int, tone: WarningNoticeTone) -> some View {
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
                .lineLimit(1).minimumScaleFactor(0.85).allowsTightening(true)
                .accessibilityHidden(true)
        }
    }

    private var trailingActions: some View {
        let showsExtension = Self.showsInlineExtension(for: state)
        return VStack(alignment: .trailing, spacing: CurfewSpacing.xSmall) {
            if showsExtension {
                Button(state.extensionRequestTitle, action: state.onRequestExtension)
                    .buttonStyle(.bordered).controlSize(.small).lineLimit(1)
                    .accessibilityIdentifier("warning-extend")
            }
            Button("Dismiss", action: state.onDismiss)
                .buttonStyle(.bordered).controlSize(showsExtension ? .small : .regular)
                .keyboardShortcut(.cancelAction).accessibilityIdentifier("warning-dismiss")
        }
    }
}
