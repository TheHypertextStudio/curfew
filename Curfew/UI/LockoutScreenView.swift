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

    var scene: LockScene?
    /// The instant the scene is drawn for; the timeline's progress reads it.
    var date: Date
    /// A still lock for the theme editor: its own clock and unlock, nothing
    /// pressable, nothing announced.
    var preview: RestScreenPreview?
    /// Shared namespace connecting the clock seamlessly across Lockout,
    /// Sunrise, and the ambient screen saver.
    var clockNamespace: Namespace.ID?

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

    private var clockDesign: Font.Design {
        model.restAppearance.clockStyle.fontDesign
    }

    private var clockProgress: Double {
        scene?.timeline.clock(at: date) ?? 1
    }

    private var wordsProgress: Double {
        scene?.timeline.words(at: date) ?? 1
    }

    /// Constraint-based layout frames for Lockout across all four presets.
    static func sceneFrames(
        in size: CGSize,
        preset: RestAppearancePreferences.SceneLayout,
        compact: Bool,
        dynamicTypeScale: CGFloat = 1.0
    ) -> HorizonSceneFrames {
        let baseClock = min(size.width * 0.14, size.height * 0.22)
        let usesSidePanel = compact
            && preset == .quietSplit
            && size.width >= 900
        let clockScale: CGFloat = compact && !usesSidePanel ? 0.42 : (usesSidePanel ? 0.68 : 1.0)
        let heroHeight = baseClock * clockScale * 1.05
        let heroWidth = min(size.width * (usesSidePanel ? 0.44 : 0.8), baseClock * clockScale * 3.6)
        let headlineSize = compact && !usesSidePanel
            ? min(24, size.height * 0.036)
            : min(44, max(26, size.height * 0.056))
        let supportHeight = compact ? headlineSize * 1.3 : headlineSize * 1.3 + 42
        let panelSize = compact
            ? CGSize(width: min(520, size.width * 0.88), height: min(410, size.height * 0.56))
            : .zero
        return HorizonSceneLayout.solve(HorizonSceneLayout.Constraints(
            viewport: size,
            dynamicTypeScale: dynamicTypeScale,
            preset: preset,
            slots: HorizonSceneSlots(
                hero: CGSize(width: heroWidth, height: heroHeight),
                supporting: CGSize(width: min(520, size.width * 0.8), height: supportHeight),
                panel: panelSize,
                footer: compact ? .zero : CGSize(width: min(460, size.width * 0.8), height: 42)
            )
        ))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let preset = model.restAppearance.sceneLayout
            let typeScale: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1.6 : 1.0
            let frames = Self.sceneFrames(
                in: size, preset: preset, compact: isCompact, dynamicTypeScale: typeScale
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
        let baseClock = min(size.width * 0.14, size.height * 0.22)
        let usesSidePanel = isCompact
            && (frames.effectivePreset == .editorialLeft || frames.effectivePreset == .quietSplit)
        let clockScale: CGFloat = isCompact && !usesSidePanel ? 0.42 : (usesSidePanel ? 0.68 : 1.0)
        let leading = frames.effectivePreset != .centered
        return ZStack(alignment: .topLeading) {
            HorizonClockView(
                date: now, design: clockDesign, baseFontSize: baseClock,
                scale: clockScale, progress: clockProgress,
                namespace: clockNamespace, reduceMotion: reduceMotion
            )
            .foregroundStyle(SundownPalette.warmWhite)
            .accessibilityFocused($clockFocused)
            .frame(
                width: frames.hero.width, height: frames.hero.height,
                alignment: leading ? .leading : .center
            )
            .position(x: frames.hero.midX, y: frames.hero.midY)

            statusCluster(leading: leading)
                .frame(
                    width: frames.supporting.width, height: frames.supporting.height,
                    alignment: leading ? .leading : .center
                )
                .position(x: frames.supporting.midX, y: frames.supporting.midY)
                .opacity(wordsProgress)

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
        if isCompact, frames.panel.height > 0 {
            ScrollView {
                panel.frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: frames.panel.width, height: frames.panel.height)
            .position(x: frames.panel.midX, y: frames.panel.midY)
            .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
        } else if frames.footer.height > 0 {
            let align: Alignment = frames.effectivePreset == .cornerAnchor
                ? .trailing : (leading ? .leading : .center)
            ground
                .frame(width: frames.footer.width, height: frames.footer.height, alignment: align)
                .position(x: frames.footer.midX, y: frames.footer.midY)
                .opacity(wordsProgress)
        }
    }

    private func statusCluster(leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: CurfewSpacing.small) {
            Text(content.headline)
                .sundownFont(.headline, size: isCompact ? 22 : 34)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.opacity)
            if let line = content.line, !isCompact {
                Label {
                    Text(line)
                } icon: {
                    content.symbol.image
                }
                .sundownFont(.strong, size: 16)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.opacity)
                .accessibilityIdentifier("lockout-unlock-line")
            }
            if !isCompact, preview == nil, let shutdown = model.shutdownStatusLine {
                Text(shutdown)
                    .sundownFont(.body, size: 13)
                    .foregroundStyle(SundownPalette.supportingText)
            }
        }
        .foregroundStyle(SundownPalette.warmWhite)
        .multilineTextAlignment(leading ? .leading : .center)
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: content.headline
        )
    }

    // MARK: Ground

    private var ground: some View {
        HStack(spacing: CurfewSpacing.large) {
            if preview != nil {
                QuietLockButton(title: voice.overrideEntry, symbol: .override) {}
                    .allowsHitTesting(false)
            } else if beat.scene.isCurfew {
                if model.overridesRemaining == 0 {
                    Text(voice.noOverridesLeft)
                        .foregroundStyle(SundownPalette.supportingText)
                } else {
                    QuietLockButton(title: voice.overrideEntry, symbol: .override) {
                        model.beginOverrideRequest()
                    }
                    .accessibilityIdentifier("override-entry")
                }
            }
            if preview == nil {
                RestSaverControl()
            }
        }
        .font(.system(size: 15, weight: .medium))
    }

    @ViewBuilder
    private var panel: some View {
        switch beat.panel {
        case .overrideComposer:
            OverrideComposer()
        case .eveningReflection:
            EveningReflectionCard(usesSolidPanels: reduceTransparency)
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

/// The surface under panels that float over the sky or the desktop: system
/// glass tinted toward night so warm white text reads over any wallpaper,
/// a solid night panel under Reduce Transparency, and an outline under
/// Increase Contrast.
struct NightPanelSurface: ViewModifier {
    var cornerRadius = CurfewRadius.panel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizonPalette) private var palette

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill = HorizonGlassLook.solidFill(palette)
        Group {
            if reduceTransparency {
                content.background(fill.opacity(0.94), in: shape)
            } else {
                // The glass sits behind the panel rather than around it, so
                // a click still reaches the close-out's text field and gives
                // it keyboard focus.
                content.background {
                    Color.clear.glassEffect(.regular.tint(fill.opacity(0.55)), in: shape)
                }
            }
        }
        .overlay {
            if contrast == .increased {
                shape.stroke(HorizonGlassLook.outline, lineWidth: 1)
            }
        }
    }
}

extension View {
    func nightPanel(cornerRadius: CGFloat = CurfewRadius.panel) -> some View {
        modifier(NightPanelSurface(cornerRadius: cornerRadius))
    }
}

/// The lock's secondary control: a quiet Liquid Glass capsule at the bottom
/// edge that stays subordinate to the clock while feeling tactile on hover.
struct QuietLockButton: View {
    let title: String
    let symbol: HorizonSymbol
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let look = HorizonGlassLook.resolve(
            reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased
        )
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                symbol.image
            }
            .sundownFont(.button, size: 13)
            .padding(.horizontal, CurfewSpacing.large)
            .padding(.vertical, CurfewSpacing.small)
        }
        .buttonStyle(.plain)
        .foregroundStyle(SundownPalette.warmWhite.opacity(isHovered ? 0.96 : 0.84))
        .background {
            Color.clear.horizonGlassBackground(in: Capsule(), look: look, interactive: true)
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    SundownPalette.warmWhite.opacity(isHovered ? 0.28 : 0.14),
                    lineWidth: 0.75
                )
        }
        .contentShape(Capsule())
        .onHover { isHovered = $0 }
    }
}
