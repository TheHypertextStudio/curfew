import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The lock, laid out like the prototype's `lock` phase: the clock centred
/// in the sky, "That's the day." under it, the unlock line with the lock
/// symbol, and one quiet text button on the ground, "Need to get back in?".
/// Opening the override composer or the evening close-out lifts the clock
/// and makes room on the same scene.
struct LockoutScreenView: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.curfewBeat) private var stageBeat
    @AccessibilityFocusState private var clockFocused: Bool
    @State private var panelContentHeight: CGFloat = 0
    @State private var isUnlockHovered = false
    @Namespace private var overrideGlass

    var scene: LockScene?
    /// The instant the scene is drawn for; the timeline's progress reads it.
    var date: Date
    /// A still lock for the theme editor: its own clock and unlock, nothing
    /// pressable, nothing announced.
    var preview: RestScreenPreview?
    /// Shared namespace connecting the clock seamlessly across Lockout,
    /// Sunrise, and the ambient screen saver.
    var clockNamespace: Namespace.ID?
    var safeInsets: HorizonSceneLayout.Insets = .zero

    private var voice: VoicePack {
        model.voice
    }

    private var now: Date {
        preview?.now ?? model.currentTime
    }

    private var beat: CurfewBeat {
        stageBeat ?? model.beat
    }

    private var restriction: RestRestrictionStatus {
        switch beat.scene {
        case .curfew(let night): night.restriction
        case .evening(let carryover): carryover.restriction
        default: model.restRestrictionStatus
        }
    }

    private var leadMinutes: Int {
        if case .curfew(let night) = beat.scene {
            return night.leadMinutes
        }
        return model.restAppearance.sunriseLeadMinutes
    }

    private var content: LockScreenContent {
        LockScreenContent.resolve(
            status: preview.map { .lockedUntil($0.unlock) } ?? restriction,
            now: now,
            leadMinutes: leadMinutes, voice: voice
        )
    }

    private var isCompact: Bool {
        preview == nil && beat.panel != .none
    }

    private var restrictionStatus: RestRestrictionStatus {
        preview.map { .lockedUntil($0.unlock) } ?? restriction
    }

    private var showsUnlockInStatus: Bool {
        LockScreenContent.showsUnlockLineAtRest(
            status: restrictionStatus,
            isLeadIn: content.isLeadIn,
            showsUnlockTimeAtRest: model.restAppearance.showsUnlockTimeAtRest,
            isInteracting: false
        )
    }

    private var clockDesign: Font.Design {
        model.restAppearance.clockStyle.fontDesign
    }

    private var clockProgress: Double {
        scene?.timeline.clock(at: date) ?? 1
    }

    private var wordsProgress: Double {
        scene?.timeline.words(at: date) ?? 1
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let preset = model.restAppearance.sceneLayout
            let typeScale = Self.effectiveTypeScale(for: dynamicTypeSize)
            let frames = Self.sceneFrames(
                in: size,
                preset: preset,
                compact: isCompact,
                showsUnlockLine: showsUnlockInStatus,
                clockStyle: model.restAppearance.clockStyle,
                safeInsets: safeInsets,
                dynamicTypeScale: typeScale,
                includesLeaveButtonRoom: preview == nil && beat.isEvening
            )
            sceneLayer(frames: frames, size: size)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(content.accessibilitySummary)
        .accessibilityIdentifier("lockout-screen")
        .onAppear(perform: announce)
        .onChange(of: content.isLeadIn) { wasLeadIn, isLeadIn in
            guard preview == nil, !wasLeadIn, isLeadIn else { return }
            CurfewAccessibilityAnnouncer.shared.announce(content.accessibilitySummary)
        }
    }

    private func sceneLayer(frames: HorizonSceneFrames, size: CGSize) -> some View {
        let metrics = Self.clockMetrics(
            for: now, in: size, preset: model.restAppearance.sceneLayout,
            compact: isCompact, style: model.restAppearance.clockStyle, safeInsets: safeInsets
        )
        let visualClock = metrics.baseFontSize * metrics.scale
        let leading = frames.effectivePreset != .centered
        let headlineSize = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: visualClock)
        let lockupGap = HorizonOpticalMetrics.displayToSubtitleGap(
            clockSize: visualClock, subtitleSize: headlineSize,
            style: model.restAppearance.clockStyle
        )
        return ZStack(alignment: .topLeading) {
            VStack(alignment: leading ? .leading : .center, spacing: lockupGap) {
                HorizonClockView(
                    date: now, design: clockDesign, baseFontSize: metrics.baseFontSize,
                    scale: metrics.scale, scaleAnchor: leading ? .leading : .center,
                    progress: clockProgress,
                    namespace: clockNamespace, reduceMotion: reduceMotion
                )
                .foregroundStyle(SundownPalette.warmWhite)
                .accessibilityFocused($clockFocused)

                statusCluster(leading: leading, clockSize: visualClock)
                    .opacity(wordsProgress)
            }
            .frame(
                width: frames.hero.width, height: frames.hero.height,
                alignment: leading ? .leading : .center
            )
            .position(x: frames.hero.midX, y: frames.hero.midY)

            lowerLayer(frames: frames, leading: leading)
        }
        .frame(width: size.width, height: size.height)
        .animation(
            CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion), value: isCompact
        )
        .animation(
            CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion),
            value: model.restAppearance.sceneLayout
        )
        .animation(
            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion), value: beat.panel
        )
    }

    @ViewBuilder
    private func lowerLayer(frames: HorizonSceneFrames, leading: Bool) -> some View {
        let trailing = frames.effectivePreset == .cornerAnchor
            || frames.effectivePreset == .quietSplit
        let align: Alignment = trailing ? .trailing : (leading ? .leading : .center)
        if isCompact, frames.panel.height > 0 {
            let panelAnchor: UnitPoint = trailing
                ? .bottomTrailing : (leading ? .bottomLeading : .bottom)
            LockoutPanelContainer(
                panel: panel,
                size: frames.panel,
                panelKey: beat.panel,
                measuredHeight: $panelContentHeight
            )
            .position(x: frames.panel.midX, y: frames.panel.midY)
            .transition(
                reduceMotion
                    ? .opacity
                    : .scale(scale: 0.94, anchor: panelAnchor).combined(with: .opacity)
            )
        } else if frames.footer.height > 0 {
            GlassEffectContainer(spacing: CurfewSpacing.xLarge) {
                ground(leading: align == .leading)
                    .frame(
                        width: frames.footer.width, height: frames.footer.height,
                        alignment: align
                    )
                    .position(x: frames.footer.midX, y: frames.footer.midY)
                    .opacity(wordsProgress)
            }
            .transition(.opacity)
        }
    }

    private func statusCluster(leading: Bool, clockSize: CGFloat) -> some View {
        let headlineSize = HorizonOpticalMetrics.lockoutHeadlineSize(forClockSize: clockSize)
        return VStack(alignment: leading ? .leading : .center, spacing: CurfewSpacing.xSmall) {
            Text(content.headline)
                .sundownFont(.headline, size: headlineSize)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.opacity)
            if showsUnlockInStatus, let line = content.line, !isCompact {
                Label {
                    Text(line)
                } icon: {
                    content.symbol.image
                        .font(.system(size: 12, weight: .medium))
                }
                .sundownFont(.body, size: 14)
                .foregroundStyle(SundownPalette.supportingText)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion, offsetY: 4))
                .accessibilityIdentifier("lockout-unlock-line")
            }
            if !isCompact, preview == nil, let shutdown = model.shutdownStatusLine {
                Text(shutdown)
                    .sundownFont(.body, size: 13)
                    .foregroundStyle(SundownPalette.supportingText)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .multilineTextAlignment(leading ? .leading : .center)
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: showsUnlockInStatus
        )
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: content.headline
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.shutdownStatusLine
        )
    }
}

extension LockoutScreenView {
    // MARK: Ground

    private func ground(leading: Bool) -> some View {
        HStack(spacing: CurfewSpacing.large) {
            if preview != nil {
                QuietLockButton(
                    title: voice.overrideEntry, symbol: .override,
                    glassID: "override-dialog", glassNamespace: overrideGlass
                ) {}
                    .allowsHitTesting(false)
            } else if beat.scene.isCurfew {
                if model.overridesRemaining == 0 {
                    Text(voice.noOverridesLeft)
                        .foregroundStyle(SundownPalette.supportingText)
                        .transition(.opacity)
                } else {
                    QuietLockButton(
                        title: voice.overrideEntry, symbol: .override,
                        glassID: "override-dialog", glassNamespace: overrideGlass
                    ) {
                        isUnlockHovered = false
                        model.beginOverrideRequest()
                    }
                    .onHover { isUnlockHovered = $0 }
                    .transition(.opacity)
                    .accessibilityIdentifier("override-entry")
                }
            }
            if preview == nil {
                RestSaverControl()
                    .transition(.opacity)
            }
        }
        .font(.system(size: 15, weight: .medium))
        .overlay(alignment: leading ? .trailing : .leading) {
            hoveredUnlockLine(leading: leading)
        }
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isUnlockHovered
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: model.overridesRemaining
        )
    }

    /// The unlock time beside the controls while the pointer is on Unlock Mac.
    /// It hangs off their edge and takes no room in the row: making room for it
    /// slid the button out from under the pointer, and the click was lost.
    @ViewBuilder
    private func hoveredUnlockLine(leading: Bool) -> some View {
        if !showsUnlockInStatus, isUnlockHovered, let line = content.line {
            Label {
                Text(line)
            } icon: {
                content.symbol.image
                    .font(.system(size: 11, weight: .medium))
            }
            .sundownFont(.body, size: 13)
            .foregroundStyle(SundownPalette.supportingText)
            .lineLimit(1)
            .fixedSize()
            .accessibilityIdentifier("lockout-hover-unlock-line")
            .padding(leading ? .leading : .trailing, CurfewSpacing.large)
            // No width of its own, so the text grows away from the controls.
            .frame(width: 0, alignment: leading ? .leading : .trailing)
            .allowsHitTesting(false)
            .transition(
                reduceMotion
                    ? .opacity
                    : .opacity.combined(with: .move(edge: leading ? .leading : .trailing))
            )
        }
    }

    @ViewBuilder
    private var panel: some View {
        switch beat.panel {
        case .overrideComposer:
            OverrideComposer(
                unlockLine: content.line,
                appliesPanelSurface: false
            )
        case .eveningReflection:
            EveningReflectionCard(
                usesSolidPanels: reduceTransparency, appliesPanelSurface: false
            )
        case .none:
            EmptyView()
        }
    }

    private func announce() {
        guard preview == nil, beat.scene.isCurfew else { return }
        CurfewAccessibilityAnnouncer.shared.announce(content.accessibilitySummary)
        clockFocused = Self.clockTakesFocus(
            closeOutPending: beat.restContent == .evening,
            composerVisible: beat.panel == .overrideComposer
        )
    }

    /// The clock takes VoiceOver focus only when nothing on the lock waits for
    /// words. Holding it on the clock while the close-out or the override
    /// composer is open kept a click from focusing their text field.
    static func clockTakesFocus(closeOutPending: Bool, composerVisible: Bool) -> Bool {
        !closeOutPending && !composerVisible
    }
}

/// Hosts the evening close-out or override dialog outside
/// `GlassEffectContainer`, keeping `.nightPanel()` outside `ScrollView` so
/// macOS 27.2 composites Liquid Glass behind the form instead of over it.
private struct LockoutPanelContainer<Panel: View>: View {
    let panel: Panel
    let size: CGRect
    let panelKey: BeatPanel
    @Binding var measuredHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CurfewRadius.panel, style: .continuous)
        let fittedHeight = measuredHeight > 0 ? min(measuredHeight, size.height) : size.height
        ScrollView {
            panel
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    measuredHeight = height
                }
        }
        .defaultScrollAnchor(.top)
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: size.width, height: fittedHeight)
        .clipShape(shape)
        .nightPanel()
        .animation(
            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion),
            value: fittedHeight
        )
    }
}
