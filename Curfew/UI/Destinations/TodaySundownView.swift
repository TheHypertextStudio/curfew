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
    var oneThingEditTrigger = 0
    /// Forces the inline One Thing editor open for snapshot verification.
    var oneThingStartsEditing = false
    var voice: VoicePack = .standard
    var sceneLayout: RestAppearancePreferences.SceneLayout = .centered
    var safeInsets: HorizonSceneLayout.Insets = .zero
    var extendsBackground = true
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
    @State private var peekHours: Double = 0
    @State private var isDraggingSun = false

    private var activeHorizon: HorizonFrame {
        guard peekHours != 0 else { return horizon }
        let shifted = horizon.elevation - abs(peekHours) * 0.12
        let clampedX = min(0.88, max(0.12, horizon.sun.x + peekHours * 0.055))
        let clampedY = max(0.32, horizon.sun.y - abs(peekHours) * 0.045)
        return HorizonFrame(
            sun: HorizonPoint(x: clampedX, y: clampedY),
            sunWeight: horizon.sunWeight,
            moon: horizon.moon,
            moonWeight: horizon.moonWeight,
            elevation: max(-0.35, min(0.95, shifted)),
            moonPhase: horizon.moonPhase
        )
    }

    var body: some View {
        let framedHorizon = activeHorizon.framedForInteractiveFloor()
        ZStack(alignment: .top) {
            // Drawn full-bleed so the stepped sky fills the entire Today
            // canvas down to the bottom edge without a dark ground bar; the
            // extension effect carries it beneath the system sidebar.
            GeometryReader { proxy in
                let skySize = Self.skySize(for: proxy.size)
                HorizonSkyView(
                    today: framedHorizon, isDayRunning: isDayRunning,
                    palette: palette,
                    regions: { fullSky in
                        Self.legibilityRegions(
                            visibleSize: proxy.size, skySize: fullSky,
                            preset: sceneLayout,
                            showsOneThing: presentation.showsOneThing,
                            oneThingText: oneThing?.text,
                            safeInsets: safeInsets,
                            dynamicTypeScale: effectiveTypeScale
                        )
                    }
                )
                .frame(width: skySize.width, height: skySize.height)
                if extendsBackground, !reduceMotion, framedHorizon.sunWeight >= 0.05 {
                    sunPeekHandle(framed: framedHorizon, skySize: skySize, viewSize: proxy.size)
                }
            }
            .clipped()
            .conditionalBackgroundExtension(extendsBackground)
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
        .environment(\.horizonElevation, framedHorizon.elevation)
        .environment(\.colorScheme, .dark)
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

    private func sunPeekHandle(
        framed: HorizonFrame, skySize: CGSize, viewSize: CGSize
    ) -> some View {
        let sunX = framed.sun.x * skySize.width
        let sunY = (1 - framed.sun.y) * skySize.height
        let clampedX = min(max(sunX, 60), max(60, viewSize.width - 60))
        let clampedY = min(max(sunY, 60), max(60, viewSize.height - 140))
        return ZStack {
            Circle()
                .fill(Color.clear)
                .frame(width: 96, height: 96)
                .contentShape(Circle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            isDraggingSun = true
                            peekHours = min(4, max(-4, Double(value.translation.width) / 48.0))
                        }
                        .onEnded { _ in
                            isDraggingSun = false
                            withAnimation(
                                CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)
                            ) {
                                peekHours = 0
                            }
                        }
                )
            if isDraggingSun || abs(peekHours) > 0.05 {
                let offsetMinutes = Int((peekHours * 60).rounded())
                let label = offsetMinutes == 0
                    ? "Now"
                    : (offsetMinutes > 0
                        ? "+\(offsetMinutes)m ahead"
                        : "\(offsetMinutes)m back")
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SundownPalette.warmWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .nightPanel(cornerRadius: 12)
                    .offset(y: -58)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .position(x: clampedX, y: clampedY)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isDraggingSun || abs(peekHours) > 0.05
        )
        .accessibilityHidden(true)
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
        oneThingText: String? = nil,
        safeInsets: HorizonSceneLayout.Insets = .zero,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let sky = skySize(for: size)
        let metrics = TodayMetrics.window(sky)
        let clockHeight = HorizonOpticalMetrics.opticalHeroHeight(
            fontSize: metrics.numeral, style: .rounded
        )
        let lineHeight = HorizonOpticalMetrics.glyphMetrics(
            fontSize: metrics.line, style: .rounded
        ).lineHeight
        let displayGap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: metrics.numeral, subtitleSize: metrics.line, style: .rounded
        )
        let heroHeight = clockHeight + displayGap + lineHeight
        let clockWidth = HorizonOpticalMetrics.clockWidth(
            numerals: "12:00", period: nil, fontSize: metrics.numeral, style: .rounded
        )
        let heroWidth = min(size.width * 0.72, max(clockWidth, metrics.numeral * 2.45, 360))
        let actionsHeight: CGFloat = ceil(46 * max(1.0, dynamicTypeScale * 0.72))
        let oneThingHeight = Self.oneThingHeight(
            shows: showsOneThing, text: oneThingText,
            fontSize: metrics.oneThing, dynamicTypeScale: dynamicTypeScale
        )
        let lowerHeight = actionsHeight + (showsOneThing ? oneThingHeight + 14 : 0)
        let lowerWidth = showsOneThing
            ? min(max(360, metrics.groundWidth), 480)
            : min(size.width * 0.65, 360)
        let slots = HorizonSceneSlots(
            hero: CGSize(width: heroWidth, height: heroHeight),
            supporting: .zero,
            actions: CGSize(width: lowerWidth, height: lowerHeight),
            oneThing: .zero
        )
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size,
            safeInsets: safeInsets,
            dynamicTypeScale: dynamicTypeScale,
            preset: preset,
            displayGap: displayGap,
            slots: slots
        ))
    }

    private static func oneThingHeight(
        shows: Bool, text: String?, fontSize: CGFloat, dynamicTypeScale: CGFloat
    ) -> CGFloat {
        guard shows else { return 0 }
        let isSingleLine = (text?.count ?? 0) <= 42
        let scale = max(1.0, dynamicTypeScale)
        if isSingleLine {
            return ceil(fontSize * scale * 1.3 + 12)
        }
        return HorizonOpticalMetrics.oneThingSlotHeight(
            fontSize: fontSize, dynamicTypeScale: dynamicTypeScale
        )
    }

    static func legibilityRegions(
        visibleSize: CGSize,
        skySize: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        showsOneThing: Bool,
        oneThingText: String? = nil,
        safeInsets: HorizonSceneLayout.Insets = .zero,
        dynamicTypeScale: CGFloat = 1.0
    ) -> TodayTextRegions {
        let frames = sceneFrames(
            in: visibleSize, preset: preset, showsOneThing: showsOneThing,
            oneThingText: oneThingText,
            safeInsets: safeInsets, dynamicTypeScale: dynamicTypeScale
        )
        let (_, needs) = frames.legibility(in: visibleSize, skySize: skySize, padding: 8)
        let fallback = HorizonUnitRegion(minX: 0.35, maxX: 0.65, minY: 0.45, maxY: 0.65)
        let heroRegion = needs.first?.region ?? fallback
        var oneThingRegion: HorizonUnitRegion?
        if showsOneThing, frames.actions.height > 0 {
            let skyW = max(Double(skySize.width), 1)
            let skyH = max(Double(skySize.height), 1)
            let rect = CGRect(
                x: frames.actions.minX,
                y: frames.actions.minY,
                width: frames.actions.width,
                height: max(36, frames.actions.height - 56)
            ).insetBy(dx: -8, dy: -6)
            oneThingRegion = HorizonUnitRegion(
                minX: min(max(Double(rect.minX) / skyW, 0), 1),
                maxX: min(max(Double(rect.maxX) / skyW, 0), 1),
                minY: min(max(1 - Double(rect.maxY) / skyH, HorizonGeometry.horizon), 1),
                maxY: min(max(1 - Double(rect.minY) / skyH, HorizonGeometry.horizon), 1)
            )
        }
        return TodayTextRegions(
            numerals: heroRegion,
            line: heroRegion,
            oneThing: oneThingRegion,
            actions: nil
        )
    }
}

extension TodaySundownView {
    private var effectiveTypeScale: CGFloat {
        LockoutScreenView.effectiveTypeScale(for: dynamicTypeSize)
    }

    private func layout(in size: CGSize) -> some View {
        let metrics = TodayMetrics.window(Self.skySize(for: size))
        let frames = Self.sceneFrames(
            in: size, preset: sceneLayout, showsOneThing: presentation.showsOneThing,
            oneThingText: oneThing?.text,
            safeInsets: safeInsets, dynamicTypeScale: effectiveTypeScale
        )
        let leading = frames.effectivePreset != .centered
        let displayGap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: metrics.numeral, subtitleSize: metrics.line, style: .rounded
        )
        return ZStack(alignment: .topLeading) {
            if frames.hero.height > 0 {
                heroStack(frames: frames, metrics: metrics, leading: leading, gap: displayGap)
            }
            lowerLayers(frames: frames, metrics: metrics, leading: leading)
        }
        .frame(width: size.width, height: size.height)
        .animation(
            CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion),
            value: sceneLayout
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.line
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.headline
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: presentation.showsOneThing
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: safeInsets
        )
    }

    private func heroStack(
        frames: HorizonSceneFrames, metrics: TodayMetrics, leading: Bool, gap: CGFloat
    ) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: gap) {
            headlineView(metrics: metrics, leading: leading)
                .transition(.opacity)
            if let line = presentation.line {
                TodayLine(text: line, symbol: presentation.lineSymbol, size: metrics.line)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .frame(
            width: frames.hero.width, height: frames.hero.height,
            alignment: leading ? .leading : .center
        )
        .position(x: frames.hero.midX, y: frames.hero.midY)
        .accessibilitySortPriority(3)
    }

    @ViewBuilder
    private func lowerLayers(
        frames: HorizonSceneFrames, metrics: TodayMetrics, leading: Bool
    ) -> some View {
        let trailing = frames.effectivePreset == .cornerAnchor
            || frames.effectivePreset == .quietSplit
        let bottomAlign: Alignment = trailing ? .bottomTrailing :
            (leading ? .bottomLeading : .bottom)
        let hAlign: HorizontalAlignment = trailing ? .trailing : (leading ? .leading : .center)
        let maxAvailable = max(
            frames.actions.height,
            frames.actions.maxY - frames.hero.maxY - CurfewSpacing.medium
        )
        let boxHeight = min(max(frames.actions.height, 200), maxAvailable)
        if frames.actions.height > 0 {
            VStack(alignment: hAlign, spacing: 14) {
                if presentation.showsOneThing {
                    OneThingView(
                        oneThing: oneThing, size: metrics.oneThing, voice: voice,
                        editTrigger: oneThingEditTrigger,
                        startsEditing: oneThingStartsEditing,
                        onDone: onOneThingDone, onSave: onSaveOneThing
                    )
                    .transition(.opacity)
                    .accessibilitySortPriority(2)
                }
                TodayActions(
                    presentation: presentation, voice: voice, holdDuration: holdDuration,
                    stacked: metrics.stacksActions, onTurnOn: onTurnOn, onMoreTime: onMoreTime,
                    onCallItADay: onCallItADay
                )
                .accessibilitySortPriority(1)
            }
            .frame(width: frames.actions.width, height: boxHeight, alignment: bottomAlign)
            .position(x: frames.actions.midX, y: frames.actions.maxY - boxHeight / 2)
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
