import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The Today surface, driven by plain values so it renders live (through
/// ``TodayView``) and in the snapshot tier.
///
/// The sky holds time and voice: the countdown, "until curfew at (time)" or
/// the warning line, and the two hold-to-confirm actions just above the
/// horizon. The ground holds what the person does: the one thing.
struct TodaySundownView: View {
    var horizon: HorizonFrame = Self.previewHorizon
    var isDayRunning = false
    var presentation: TodayPresentation
    var oneThing: TodayOneThing?
    var voice: VoicePack = .standard
    var sceneLayout: RestAppearancePreferences.SceneLayout = .centered
    var holdDuration: TimeInterval = CurfewAppModel.extensionConfirmationHoldSeconds
    var showAccessibilityWarning = false
    /// True for the brief window after Accessibility trust is granted.
    var showAccessibilityGranted = false
    var onTurnOn: () -> Void = {}
    var onMoreTime: () -> Void = {}
    var onCallItADay: () -> Void = {}
    var onOneThingDone: (Bool) -> Void = { _ in }
    var onSaveOneThing: (String) -> Bool = { _ in true }
    var onResolveAccessibility: () -> Void = {}
    @Environment(\.horizonPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ZStack(alignment: .top) {
            // Drawn full-bleed so the stepped sky fills the entire Today
            // canvas down to the bottom edge without a dark ground bar; the
            // extension effect carries it beneath the system sidebar.
            GeometryReader { proxy in
                let skySize = Self.skySize(for: proxy.size)
                HorizonSkyView(
                    today: horizon.framedForInteractiveFloor(), isDayRunning: isDayRunning,
                    palette: palette,
                    regions: { fullSky in
                        Self.legibilityRegions(
                            visibleSize: proxy.size, skySize: fullSky,
                            preset: sceneLayout,
                            showsOneThing: presentation.showsOneThing,
                            dynamicTypeScale: dynamicTypeSize.isAccessibilitySize ? 1.6 : 1.0
                        )
                    }
                )
                .frame(width: skySize.width, height: skySize.height)
            }
            .clipped()
            .backgroundExtensionEffect()
            .ignoresSafeArea(.container, edges: .vertical)
            GeometryReader { proxy in
                layout(in: proxy.size)
            }
            .ignoresSafeArea(.container, edges: .vertical)
            TodayHealthBanner(
                showWarning: showAccessibilityWarning,
                showGranted: showAccessibilityGranted,
                onResolve: onResolveAccessibility
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: showAccessibilityGranted
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: showAccessibilityWarning
        )
    }

    /// The full Horizon canvas tall enough that the horizon line falls on the
    /// window's bottom edge, leaving only stepped sky across Today.
    static func skySize(for visibleSize: CGSize) -> CGSize {
        HorizonGeometry.fullBleedSkySize(for: visibleSize)
    }

    static func sceneFrames(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        showsOneThing: Bool,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let sky = skySize(for: size)
        let metrics = TodayMetrics.window(sky)
        let heroHeight = metrics.numeral * 1.15
        let heroWidth = min(size.width * 0.68, metrics.numeral * 2.55)
        let lineHeight = metrics.line * 1.5
        let actionsHeight: CGFloat = 46
        let oneThingHeight: CGFloat = showsOneThing ? 56 : 0
        let slots = HorizonSceneSlots(
            hero: CGSize(width: heroWidth, height: heroHeight),
            supporting: CGSize(width: min(size.width * 0.7, 420), height: lineHeight),
            actions: CGSize(width: min(size.width * 0.65, 360), height: actionsHeight),
            oneThing: showsOneThing
                ? CGSize(width: min(metrics.groundWidth, 480), height: oneThingHeight)
                : .zero
        )
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size,
            dynamicTypeScale: dynamicTypeScale,
            preset: preset,
            slots: slots
        ))
    }

    static func legibilityRegions(
        visibleSize: CGSize,
        skySize: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        showsOneThing: Bool,
        dynamicTypeScale: CGFloat = 1.0
    ) -> TodayTextRegions {
        let frames = sceneFrames(
            in: visibleSize, preset: preset, showsOneThing: showsOneThing,
            dynamicTypeScale: dynamicTypeScale
        )
        let (_, needs) = frames.legibility(in: visibleSize, skySize: skySize, padding: 12)
        let fallback = HorizonUnitRegion(minX: 0.35, maxX: 0.65, minY: 0.45, maxY: 0.65)
        let bySlot = Dictionary(
            uniqueKeysWithValues: zip(frames.visibleFrames.map(\.0), needs.map(\.region))
        )
        return TodayTextRegions(
            numerals: bySlot[.hero] ?? fallback,
            line: bySlot[.supporting] ?? fallback,
            oneThing: bySlot[.oneThing],
            actions: bySlot[.actions] ?? fallback
        )
    }

    private func layout(in size: CGSize) -> some View {
        let metrics = TodayMetrics.window(Self.skySize(for: size))
        let frames = Self.sceneFrames(
            in: size, preset: sceneLayout, showsOneThing: presentation.showsOneThing,
            dynamicTypeScale: dynamicTypeSize.isAccessibilitySize ? 1.6 : 1.0
        )
        let leading = frames.effectivePreset != .centered
        return ZStack(alignment: .topLeading) {
            if frames.hero.height > 0 {
                headlineView(metrics: metrics, leading: leading)
                    .frame(
                        width: frames.hero.width, height: frames.hero.height,
                        alignment: leading ? .leading : .center
                    )
                    .position(x: frames.hero.midX, y: frames.hero.midY)
                    .accessibilitySortPriority(3)
            }
            if let line = presentation.line, frames.supporting.height > 0 {
                TodayLine(text: line, symbol: presentation.lineSymbol, size: metrics.line)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .frame(
                        width: frames.supporting.width, height: frames.supporting.height,
                        alignment: leading ? .leading : .center
                    )
                    .position(x: frames.supporting.midX, y: frames.supporting.midY)
                    .accessibilityHidden(true)
            }
            lowerLayers(frames: frames, metrics: metrics, leading: leading)
        }
        .frame(width: size.width, height: size.height)
        .animation(
            CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion),
            value: sceneLayout
        )
    }

    @ViewBuilder
    private func lowerLayers(
        frames: HorizonSceneFrames, metrics: TodayMetrics, leading: Bool
    ) -> some View {
        let trailing = frames.effectivePreset == .cornerAnchor
            || frames.effectivePreset == .quietSplit
        let align: Alignment = trailing ? .trailing : (leading ? .leading : .center)
        if frames.actions.height > 0 {
            TodayActions(
                presentation: presentation, voice: voice, holdDuration: holdDuration,
                stacked: metrics.stacksActions, onTurnOn: onTurnOn, onMoreTime: onMoreTime,
                onCallItADay: onCallItADay
            )
            .frame(width: frames.actions.width, height: frames.actions.height, alignment: align)
            .position(x: frames.actions.midX, y: frames.actions.midY)
            .accessibilitySortPriority(1)
        }
        if presentation.showsOneThing, frames.oneThing.height > 0 {
            OneThingView(
                oneThing: oneThing, size: metrics.oneThing, voice: voice,
                onDone: onOneThingDone, onSave: onSaveOneThing
            )
            .frame(width: frames.oneThing.width, alignment: align)
            .position(x: frames.oneThing.midX, y: frames.oneThing.midY)
            .accessibilitySortPriority(2)
        }
    }

    private func headlineView(metrics: TodayMetrics, leading: Bool) -> some View {
        Group {
            switch presentation.headline {
            case .countdown(let value):
                TodayCountdown(value: value, size: metrics.numeral)
            case .statement(let text):
                Text(text)
                    .sundownFont(.headline, size: metrics.statement)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .multilineTextAlignment(leading ? .leading : .center)
        .accessibilityRepresentation {
            Text(presentation.spokenTime)
                .accessibilityAddTraits(.updatesFrequently)
        }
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
            line: 15,
            oneThing: 19,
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

/// The countdown numerals. They roll as they change, counting down, and swap
/// without moving under Reduce Motion.
struct TodayCountdown: View {
    var value: String
    var size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        countdownText
            .sundownFont(.display, size: size)
            .monospacedDigit()
            .tracking(-0.03 * size)
            // Tracking also trails the last figure; shift it back so the
            // figures, not their box, sit on the centre line.
            .offset(x: -0.015 * size)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: value)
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

extension TodaySundownView {
    /// Mid-afternoon on a 7 AM to 6 PM day, for previews and the snapshot tier.
    static var previewHorizon: HorizonFrame {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let afternoon = calendar.date(bySettingHour: 15, minute: 30, second: 0, of: today) ?? today
        return HorizonMoment.unscheduled(now: afternoon).frame
    }
}
