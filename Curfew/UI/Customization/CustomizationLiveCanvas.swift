import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Renders the active ``CustomizationScene`` at real scale inside the
/// customization studio, supporting direct photo focal-point dragging, live
/// time scrubbing, and an inline clock/copy overlay.
struct CustomizationLiveCanvas: View {
    @Environment(CurfewAppModel.self) var model
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Binding var studio: CustomizationStudioState
    var safeInsets: HorizonSceneLayout.Insets = .zero
    let clockNamespace: Namespace.ID
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void

    @State private var display = Self.visibleDisplay()
    @State private var scene = LockScene()
    @State private var notice = WarningNoticeState()
    @State private var isDraggingPhoto = false
    @State var isDraggingCelestial = false
    @State var celestialDetent = 0
    @State var inlineHeadlineDraft = ""
    @FocusState var inlineHeadlineFocused: Bool

    var schedule: (curfew: Date, unlock: Date) {
        studio.previewSchedule(
            near: model.currentTime,
            unlockMinutes: model.previewUnlockMinutes
        )
    }

    var resolvedDate: Date {
        studio.resolvedDate(near: model.currentTime, unlockMinutes: model.previewUnlockMinutes)
    }

    var resolvedFrame: HorizonFrame {
        studio.resolvedHorizonFrame(
            near: model.currentTime,
            unlockMinutes: model.previewUnlockMinutes
        )
    }

    private var canDragPhoto: Bool {
        model.restAppearance.background == .image
            && model.restAppearance.ownedImageFilename != nil
            && (studio.scene == .lock || studio.scene == .screenSaver)
    }

    private var canDragCelestial: Bool {
        model.restAppearance.background == .atmosphere && !canDragPhoto
    }

    private var editableHeadlineLine: VoicePack.Line? {
        switch studio.scene {
        case .lock: .lockedHeadline
        case .sunrise: .sunriseGreeting
        case .warning: .fifteenMinutes
        case .today, .screenSaver: nil
        }
    }

    var body: some View {
        ZStack {
            canvasScene
                .id(studio.scene)
                .transition(.opacity)
            if canDragPhoto {
                photoDragOverlay
            } else if canDragCelestial {
                celestialDragOverlay
            }
            if studio.isClockPopoverOpen {
                clockStylePopover
                    .transition(
                        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94))
                    )
            }
            if let line = studio.inlineEditingLine {
                inlineHeadlineEditor(for: line)
                    .transition(
                        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96))
                    )
            }
        }
        .sensoryFeedback(.selection, trigger: celestialDetent)
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: studio.scene
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: studio.isClockPopoverOpen
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: studio.inlineEditingLine
        )
        .onAppear {
            scene.settle(at: resolvedDate)
            syncNotice()
        }
        .onChange(of: studio.warningStage) { syncNotice() }
        .onChange(of: model.restAppearance) { syncNotice() }
        .onChange(of: studio.scrubHour) {
            scene.settle(at: resolvedDate)
        }
    }

    @ViewBuilder
    private var canvasScene: some View {
        switch studio.scene {
        case .today:
            TodaySundownView(
                horizon: resolvedFrame,
                presentation: todayPresentation(stage: .none, minutes: 150),
                oneThing: TodayOneThing(text: "Ship the billing migration", isDone: false),
                voice: model.voice,
                sceneLayout: model.restAppearance.sceneLayout,
                safeInsets: safeInsets,
                extendsBackground: false
            )
            .allowsHitTesting(false)
        case .warning:
            TodaySundownView(
                horizon: resolvedFrame,
                presentation: todayPresentation(
                    stage: studio.warningStage,
                    minutes: RestAppearancePreviewSubject.minutes(before: studio.warningStage)
                ),
                oneThing: TodayOneThing(text: "Ship the billing migration", isDone: false),
                voice: model.voice,
                sceneLayout: model.restAppearance.sceneLayout,
                safeInsets: safeInsets,
                extendsBackground: false
            )
            .overlay(alignment: .topTrailing) {
                WarningNoticeView(state: notice, now: resolvedDate)
                    .environment(\.colorScheme, .dark)
                    .frame(width: DuskNoticeLayer.size.width)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, safeInsets.top + 16)
                    .padding(.trailing, CurfewSpacing.xLarge)
            }
            .allowsHitTesting(false)
        case .lock, .screenSaver:
            let subject: RestScreenPreview.Subject = studio.scene == .screenSaver
                ? .screenSaver : .lock
            let preview = RestScreenPreview(
                subject: subject,
                now: resolvedDate,
                curfew: schedule.curfew,
                unlock: schedule.unlock
            )
            RestScreenView(
                model: model, display: display, scene: scene,
                preview: preview, safeInsets: safeInsets,
                externalClockNamespace: clockNamespace
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if let line = editableHeadlineLine {
                    openInlineHeadline(line)
                }
            }
            .onTapGesture {
                studio.toggleClockPopover()
            }
        case .sunrise:
            SunriseGatePreviewCanvas(
                date: resolvedDate,
                frame: resolvedFrame,
                safeInsets: safeInsets,
                clockNamespace: clockNamespace
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                openInlineHeadline(.sunriseGreeting)
            }
            .onTapGesture {
                studio.toggleClockPopover()
            }
        }
    }
}

extension CustomizationLiveCanvas {
    private var photoDragOverlay: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let focalPoint = CGPoint(
                x: model.restAppearance.focalX * size.width,
                y: model.restAppearance.focalY * size.height
            )
            ZStack {
                if isDraggingPhoto {
                    Circle()
                        .strokeBorder(SundownPalette.warmWhite.opacity(0.9), lineWidth: 2)
                        .background(Circle().fill(SundownPalette.warmWhite.opacity(0.16)))
                        .frame(width: 28, height: 28)
                        .position(focalPoint)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: isDraggingPhoto
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        isDraggingPhoto = true
                        let focalX = min(1, max(0, value.location.x / max(1, size.width)))
                        let focalY = min(1, max(0, value.location.y / max(1, size.height)))
                        onUpdate {
                            $0.focalX = focalX
                            $0.focalY = focalY
                        }
                    }
                    .onEnded { _ in
                        isDraggingPhoto = false
                    }
            )
        }
    }

    private var clockStylePopover: some View {
        HStack(spacing: CurfewSpacing.small) {
            ForEach(RestAppearancePreferences.ClockStyle.allCases, id: \.self) { style in
                let selected = model.restAppearance.clockStyle == style
                Button {
                    onUpdate { $0.clockStyle = style }
                    studio.isClockPopoverOpen = false
                } label: {
                    Text(RestAppearanceCopy.clockName(style))
                        .font(.system(size: 13, weight: .semibold, design: style.fontDesign))
                        .foregroundStyle(SundownPalette.warmWhite)
                        .padding(.horizontal, CurfewSpacing.medium)
                        .padding(.vertical, 6)
                        .background(
                            SundownPalette.warmWhite.opacity(selected ? 0.24 : 0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(CurfewSpacing.small)
        .nightPanel(cornerRadius: 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func todayPresentation(stage: WarningStage, minutes: Int) -> TodayPresentation {
        TodayPresentation.resolve(TodaySituation(
            setupComplete: true,
            enforcing: true,
            phase: stage == .none ? .working : .warning,
            warningStage: stage,
            minutesRemaining: minutes,
            upcomingCurfew: schedule.curfew,
            unlockDate: nil,
            overrideEnds: nil,
            canRequestExtension: true,
            extensionsRemaining: 2,
            canCallItADay: true
        ), voice: model.voice)
    }

    private func syncNotice() {
        notice.stage = studio.warningStage
        notice.curfew = schedule.curfew
        notice.voice = model.voice
        notice.palette = model.horizonPalette
    }

    private static func visibleDisplay() -> DisplayReveal {
        let reveal = DisplayReveal()
        reveal.isVisible = true
        return reveal
    }
}
