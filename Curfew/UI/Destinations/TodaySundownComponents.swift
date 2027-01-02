import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The countdown numerals. They roll as they change, counting down, and swap
/// without moving under Reduce Motion.
struct TodayCountdown: View {
    var value: String
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = HorizonOpticalMetrics.glyphMetrics(fontSize: size, style: .rounded)
        countdownText
            .sundownFont(.display, size: size)
            .monospacedDigit()
            .tracking(-0.03 * size)
            // Trim CoreText's unused line-box air without slicing curved
            // numeral overshoots so spacing stays proportional to real ink.
            .padding(.top, -metrics.topDeadSpace)
            .padding(
                .bottom,
                -HorizonOpticalMetrics.clockBottomDeadSpace(
                    sample: value, fontSize: size, style: .rounded
                )
            )
            .offset(x: -0.015 * size)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            .animation(
                reduceMotion ? nil : CurfewMotion.animation(.microFeedback, reduceMotion: false),
                value: value
            )
    }

    /// Softens the colon slightly so a countdown reads distinctly from a static
    /// wall clock without changing the spoken or tested string format.
    private var countdownText: Text {
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return Text(value) }
        return Text(parts[0])
            + Text(":").foregroundStyle(SundownPalette.warmWhite.opacity(0.65))
            + Text(parts[1])
    }
}

/// A status line led by its symbol at the text's weight.
struct TodayLine: View {
    var text: String
    var symbol: HorizonSymbol?
    var size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.4) {
            if let symbol {
                symbol.image
            }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sundownFont(.strong, size: size)
        .contentTransition(.opacity)
    }
}

/// Sizes for one Today surface, from the prototype's proportions: numerals
/// 13.5% of the width, the hero optically centred in the sky, and the one
/// thing anchored quietly near the lower edge.
struct TodayMetrics: Equatable {
    var numeral: CGFloat
    var statement: CGFloat
    var line: CGFloat
    var oneThing: CGFloat
    /// Numerals to the line under them. Negative where the numerals' descender
    /// space would otherwise open a gap wider than the prototype's.
    var headlineToLine: CGFloat
    /// The line to the buttons.
    var lineToActions: CGFloat
    /// The buttons' bottom edge to the window's bottom edge (the horizon).
    var actionsToHorizon: CGFloat
    /// The one thing's bottom edge to the window's bottom edge.
    var horizonToGround: CGFloat
    var groundWidth: CGFloat
    /// Stacks the two actions vertically where the width is tight.
    var stacksActions: Bool

    static func window(_ skySize: CGSize) -> TodayMetrics {
        let visibleHeight = skySize.height * (1 - HorizonGeometry.horizon)
        let numeral = min(max(skySize.width * 0.135, 64), min(visibleHeight * 0.2, 150))
        let oneThingBottom = min(max((visibleHeight * 0.095).rounded(), CurfewSpacing.xLarge), 64)
        let actionsBottom = min(
            max((visibleHeight * 0.30).rounded(), oneThingBottom + 112),
            240
        )
        return TodayMetrics(
            numeral: numeral,
            statement: (numeral * 0.34).rounded(),
            line: HorizonOpticalMetrics.todayLineSize(forNumeralSize: numeral),
            oneThing: HorizonOpticalMetrics.todayOneThingSize(forNumeralSize: numeral),
            // The numerals' line box carries their descender; pull the line up
            // into it so the visible gap is the prototype's eighth of an em.
            headlineToLine: -(numeral * 0.1).rounded(),
            lineToActions: visibleHeight < 560 ? CurfewSpacing.xLarge : CurfewSpacing.xxLarge,
            actionsToHorizon: actionsBottom,
            horizonToGround: oneThingBottom,
            groundWidth: min(560, skySize.width * 0.62),
            stacksActions: false
        )
    }

    /// The menu bar popover: the same order at a third of the scale.
    static let popover = TodayMetrics(
        numeral: 52,
        statement: 22,
        line: 13,
        oneThing: 15,
        headlineToLine: -5,
        lineToActions: CurfewSpacing.large,
        actionsToHorizon: CurfewSpacing.large,
        horizonToGround: CurfewSpacing.xLarge,
        groundWidth: 300,
        stacksActions: true
    )
}

/// The sky's half of Today: the countdown or a statement, the line under it
/// and the actions. Shared by the window and the menu bar popover.
struct TodayHero: View {
    var presentation: TodayPresentation
    var metrics: TodayMetrics
    var voice: VoicePack
    var holdDuration: TimeInterval
    var onTurnOn: () -> Void
    var onMoreTime: () -> Void
    var onCallItADay: () -> Void

    var body: some View {
        let headlineGap = presentation.isCountdown ? metrics.headlineToLine : CurfewSpacing.small
        VStack(spacing: 0) {
            VStack(spacing: headlineGap) {
                headline
                if let line = presentation.line {
                    TodayLine(text: line, symbol: presentation.lineSymbol, size: metrics.line)
                }
            }

            // One static text for the headline and its line, so VoiceOver
            // and the accessibility audit read it as text, not a bare group.
            .accessibilityRepresentation {
                Text(presentation.spokenTime)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            .accessibilitySortPriority(3)

            TodayActions(
                presentation: presentation, voice: voice, holdDuration: holdDuration,
                stacked: metrics.stacksActions, onTurnOn: onTurnOn, onMoreTime: onMoreTime,
                onCallItADay: onCallItADay
            )
            .padding(.top, metrics.lineToActions)
            .accessibilitySortPriority(1)
        }
        // Nothing is drawn behind the text: the sky beneath it is quieted
        // (`HorizonSkyView(today:)`), so it reads at every moment.
        .foregroundStyle(SundownPalette.warmWhite)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private var headline: some View {
        switch presentation.headline {
        case .countdown(let value):
            TodayCountdown(value: value, size: metrics.numeral)
        case .statement(let text):
            Text(text)
                .sundownFont(.headline, size: metrics.statement)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    @ViewBuilder
    func conditionalBackgroundExtension(_ enabled: Bool) -> some View {
        if enabled {
            backgroundExtensionEffect()
        } else {
            self
        }
    }
}

extension TodaySundownView {
    /// Mid-afternoon on a 7 AM to 6 PM day, for previews and the snapshot tier.
    static var previewHorizon: HorizonFrame {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let afternoon = calendar.date(bySettingHour: 15, minute: 30, second: 0, of: today) ?? today
        return HorizonMoment.unscheduled(now: afternoon).frame
    }
}
