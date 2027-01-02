import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI
import UniformTypeIdentifiers

/// Full-bleed, in-place Liquid Glass customization studio hosted directly over
/// Today. Every palette, layout, clock face, copy edit, and time-scrub drag
/// animates live on the actual Horizon sky with undo/redo and Escape to exit.
struct HorizonCustomizationStudioView: View {
    @Environment(CurfewAppModel.self) var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State var studio: CustomizationStudioState
    @State private var choosingImage = false
    @State var imageError: String?
    @State private var previewController: LockPreviewController?
    @State private var imageTask: Task<Void, Never>?

    @Namespace private var sceneTabPill
    @Namespace private var trayTabPill
    @Namespace private var trayGlass
    @Namespace private var studioClock

    init(initialScene: CustomizationScene = .today, initialTray: CustomizationTray = .sky) {
        _studio = State(initialValue: CustomizationStudioState(
            scene: initialScene,
            activeTray: initialTray
        ))
    }

    /// Computes safe layout insets for the live preview canvas, expanding
    /// bottom room when the Voice custom line editors are open.
    static func safeInsets(
        isDockHidden: Bool,
        activeTray: CustomizationTray,
        isVoiceLinesOpen: Bool
    ) -> HorizonSceneLayout.Insets {
        guard !isDockHidden else { return .zero }
        let bottom: CGFloat = activeTray == .voice && isVoiceLinesOpen ? 340 : 168
        return HorizonSceneLayout.Insets(top: 72, leading: 0, bottom: bottom, trailing: 0)
    }

    private var studioSafeInsets: HorizonSceneLayout.Insets {
        Self.safeInsets(
            isDockHidden: studio.isDockHidden,
            activeTray: studio.activeTray,
            isVoiceLinesOpen: studio.isVoiceLinesOpen
        )
    }

    var body: some View {
        ZStack {
            CustomizationLiveCanvas(
                studio: $studio,
                safeInsets: studioSafeInsets,
                clockNamespace: studioClock,
                onUpdate: applyThemeChange
            )
            .ignoresSafeArea(.container, edges: .vertical)

            if studio.isDockHidden {
                peekRestoreButton
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    topBar
                        .padding(.top, CurfewSpacing.medium)
                        .padding(.horizontal, CurfewSpacing.large)
                    Spacer(minLength: 0)
                    bottomDock
                        .padding(.bottom, CurfewSpacing.large)
                        .padding(.horizontal, CurfewSpacing.large)
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .bottom))
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(
            CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion),
            value: studio.isDockHidden
        )
        .onAppear {
            if previewController == nil {
                previewController = LockPreviewController(
                    presenter: LockPreviewWindowPresenter(model: model)
                )
            }
        }
        .onDisappear {
            imageTask?.cancel()
            imageTask = nil
            previewController?.dismiss()
        }
        .fileImporter(
            isPresented: $choosingImage,
            allowedContentTypes: [.jpeg, .png, .heic]
        ) { result in
            imageTask = Task { await importImage(result) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Customization studio")
        .accessibilityIdentifier("customization-studio")
    }

    // MARK: - Top Floating Bar

    private var topBar: some View {
        HStack(spacing: CurfewSpacing.medium) {
            scenePicker
            Spacer(minLength: 0)
            HorizonTimeScrubber(
                scrubHour: $studio.scrubHour,
                defaultHour: studio.scene == .sunrise
                    ? Double(model.previewUnlockMinutes + 4) / 60.0
                    : studio.scene.defaultHour,
                palette: model.horizonPalette,
                formattedTime: studio.formattedScrubTime(
                    near: model.currentTime,
                    unlockMinutes: model.previewUnlockMinutes
                )
            )
            Spacer(minLength: 0)
            topActions
        }
        .padding(.horizontal, CurfewSpacing.medium)
        .padding(.vertical, 8)
        .nightPanel(cornerRadius: 24)
    }

    private var scenePicker: some View {
        HStack(spacing: 2) {
            ForEach(CustomizationScene.allCases) { item in
                let selected = studio.scene == item
                Button {
                    withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
                        studio.scene = item
                        studio.scrubHour = nil
                        studio.isClockPopoverOpen = false
                    }
                    CurfewAccessibilityAnnouncer.shared.announce("\(item.title) preview")
                } label: {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            SundownPalette.warmWhite.opacity(selected ? 1.0 : 0.72)
                        )
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(SundownPalette.warmWhite.opacity(0.20))
                                    .modifier(OptionalMatchedGeometryEffect(
                                        id: "scene-pill",
                                        namespace: sceneTabPill,
                                        active: !reduceMotion
                                    ))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio-scene-\(item.rawValue)")
            }
        }
    }

    private var topActions: some View {
        HStack(spacing: CurfewSpacing.small) {
            Button(action: undo) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(
                        SundownPalette.warmWhite.opacity(studio.canUndo ? 0.92 : 0.35)
                    )
                    .padding(6)
            }
            .buttonStyle(.plain)
            .disabled(!studio.canUndo)
            .keyboardShortcut("z", modifiers: .command)
            .help("Undo")
            .accessibilityLabel("Undo")

            Button(action: previewFullScreen) {
                Label("Preview", systemImage: "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SundownPalette.warmWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(SundownPalette.warmWhite.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("studio-preview-lock")

            Button("Done") {
                model.isCustomizingTheme = false
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(SundownPalette.warmWhite)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(SundownPalette.emberDeep.opacity(0.92), in: Capsule())
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("studio-done")
        }
    }

    // MARK: - Bottom Floating Dock

    private var bottomDock: some View {
        GlassEffectContainer(spacing: CurfewSpacing.small) {
            VStack(spacing: CurfewSpacing.small) {
                if let imageError {
                    Text(imageError)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(SundownPalette.warmWhite)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .nightPanel(cornerRadius: 12)
                        .transition(.opacity)
                }
                ZStack {
                    activeTrayContent
                        .id(studio.activeTray)
                        .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
                }
                .animation(
                    CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion),
                    value: studio.activeTray
                )
                .padding(10)
                .nightPanel(
                    cornerRadius: 22,
                    glassID: "studio-tray",
                    glassNamespace: trayGlass
                )
                dockTabs
            }
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: imageError
            )
        }
    }

    @ViewBuilder
    private var activeTrayContent: some View {
        switch studio.activeTray {
        case .sky:
            CustomizationSkyTray(
                scene: studio.scene,
                onUpdate: applyThemeChange,
                onChooseImage: { choosingImage = true },
                onRemoveImage: removeImage,
                onSwitchScene: switchScene
            )
        case .layout:
            CustomizationLayoutTray(
                scene: studio.scene,
                onUpdate: applyThemeChange,
                onSwitchScene: switchScene
            )
        case .type:
            CustomizationTypeTray(onUpdate: applyThemeChange)
        case .voice:
            CustomizationVoiceTray(
                scene: studio.scene,
                isLinesOpen: $studio.isVoiceLinesOpen,
                onUpdate: applyThemeChange,
                onFocusLine: focusVoiceLine
            )
        }
    }
}

extension HorizonCustomizationStudioView {
    private var dockTabs: some View {
        HStack(spacing: 4) {
            ForEach(CustomizationTray.allCases) { tab in
                let selected = studio.activeTray == tab
                Button {
                    withAnimation(
                        CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion)
                    ) {
                        studio.selectTray(tab)
                    }
                    CurfewAccessibilityAnnouncer.shared.announce("\(tab.title) options")
                } label: {
                    Label(tab.title, systemImage: tab.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            SundownPalette.warmWhite.opacity(selected ? 1.0 : 0.72)
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(SundownPalette.warmWhite.opacity(0.20))
                                    .modifier(OptionalMatchedGeometryEffect(
                                        id: "tray-pill",
                                        namespace: trayTabPill,
                                        active: !reduceMotion
                                    ))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio-tab-\(tab.rawValue)")
            }
            Divider()
                .frame(height: 18)
                .overlay(SundownPalette.warmWhite.opacity(0.20))
                .padding(.horizontal, 4)
            Button {
                studio.isDockHidden = true
            } label: {
                Image(systemName: "eye.slash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SundownPalette.warmWhite.opacity(0.76))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .help("Hide controls")
            .accessibilityLabel("Hide controls")
        }
        .padding(5)
        .nightPanel(cornerRadius: 24)
    }

    private var peekRestoreButton: some View {
        Button {
            studio.isDockHidden = false
        } label: {
            Label("Show controls", systemImage: "slider.horizontal.3")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .nightPanel(cornerRadius: 20)
        }
        .buttonStyle(.plain)
        .padding(.bottom, CurfewSpacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: - Actions

    func applyThemeChange(_ change: (inout RestAppearanceDraft) -> Void) {
        studio.recordBeforeChange(model.restAppearance)
        withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
            model.updateTheme(change)
        }
    }

    func switchScene(_ target: CustomizationScene) {
        withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
            studio.scene = target
            studio.scrubHour = nil
        }
    }

    private func focusVoiceLine(_ line: VoicePack.Line) {
        switchScene(CustomizationScene(line))
        if let stage = RestAppearancePreviewSubject.stage(for: line) {
            studio.warningStage = stage
        }
    }

    private func undo() {
        guard let previous = studio.undo(current: model.restAppearance) else { return }
        withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
            model.restAppearance = previous
        }
        CurfewAccessibilityAnnouncer.shared.announce("Undid theme change")
    }

    private func previewFullScreen() {
        let schedule = studio.previewSchedule(
            near: model.currentTime,
            unlockMinutes: model.previewUnlockMinutes
        )
        previewController?.present(
            LockPreviewContent(curfew: schedule.curfew, unlock: schedule.unlock)
        )
    }
}
