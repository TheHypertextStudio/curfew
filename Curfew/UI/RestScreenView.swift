import CoreGraphics
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// A still rest screen for the theme editor: the lock (or the screen saver's
/// clock) at a fixed moment of a fixed night, drawn by the real views from
/// the person's current theme. Nothing on it can be pressed, takes focus,
/// announces itself or joins the screen saver handoff.
struct RestScreenPreview: Equatable {
    enum Subject: Equatable {
        /// The lock: clock, headline, unlock line and the override entry.
        case lock
        /// The idle scene the screen saver shows: the sky and the clock.
        case screenSaver
    }

    var subject: Subject
    var now: Date
    var curfew: Date
    var unlock: Date

    /// 9:41 PM tonight, after a 6:00 PM curfew, unlocking tomorrow at
    /// `unlockMinutes` after midnight.
    static func tonight(
        _ subject: Subject, near reference: Date, unlockMinutes: Int = 7 * 60,
        calendar: Calendar = .current
    ) -> RestScreenPreview {
        let day = calendar.startOfDay(for: reference)
        func at(_ hour: Int, _ minute: Int, days: Int = 0) -> Date {
            let base = calendar.date(byAdding: .day, value: days, to: day) ?? day
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)
                ?? base
        }
        return RestScreenPreview(
            subject: subject, now: at(21, 41), curfew: at(18, 0),
            unlock: at(unlockMinutes / 60, unlockMinutes % 60, days: 1)
        )
    }

    /// The lock's night sky at this moment, with tonight's moon.
    var frame: HorizonFrame {
        LockSceneSky.frame(for: HorizonMoment(
            now: now, dayStart: unlock.addingTimeInterval(-24 * 3600), curfew: curfew,
            nextUnlock: unlock
        ))
    }
}

/// One continuous scene per display: the sky, the lock or the morning, and
/// the arrival that plays the first time the window is seen. Content changes
/// without replacing the window, sky or editing session.
struct RestScreenView: View {
    let model: CurfewAppModel
    @Bindable var display: DisplayReveal
    let scene: LockScene
    /// Set by the theme editor: draw a still preview instead of the live lock.
    var preview: RestScreenPreview?
    /// The stage's covering beat. Without a stage the view draws the model's.
    var stage: StagePresentation?
    var safeInsets: HorizonSceneLayout.Insets = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var backgroundImage: CGImage?
    @State private var hostID = UUID()
    @Namespace private var clockTransition
    @State private var coverOpacity: Double
    @State private var previousContent: RestContentState

    init(
        model: CurfewAppModel, display: DisplayReveal, scene: LockScene,
        preview: RestScreenPreview? = nil, stage: StagePresentation? = nil,
        safeInsets: HorizonSceneLayout.Insets = .zero
    ) {
        self.model = model
        self.display = display
        self.scene = scene
        self.preview = preview
        self.stage = stage
        self.safeInsets = safeInsets
        _coverOpacity = State(initialValue: display.isVisible || preview != nil ? 0 : 1)
        _previousContent = State(
            initialValue: preview == nil ? (stage?.beat ?? model.beat).restContent : .quiet
        )
    }

    /// The covering beat this scene draws.
    var beat: CurfewBeat {
        stage?.beat ?? model.beat
    }

    private var choreography: RestAppearance.Transition {
        RestAppearance.standard.transition(
            from: previousContent, to: content, reduceMotion: reduceMotion
        )
    }

    private var motion: RestAppearance.Motion {
        RestAppearance.standard.motion(reduceMotion: reduceMotion)
    }

    private var content: RestContentState {
        preview == nil ? beat.restContent : .quiet
    }

    var showsMorning: Bool {
        preview == nil && beat.isSunrise
    }

    /// Whether the scene shows the screen saver's clock instead of the lock.
    var isAmbient: Bool {
        preview.map { $0.subject == .screenSaver } ?? beat.isAmbient
    }

    private var clockDesign: Font.Design {
        model.restAppearance.clockStyle.fontDesign
    }

    /// The lock's words and controls, beside the sky rather than inside its
    /// per-frame timeline, so a sky frame never redraws the close-out or the
    /// override composer while someone types in them. Their own timeline runs
    /// only while the arrival plays.
    private var lock: some View {
        let arriving = preview == nil && !scene.isSettled
            && scene.timeline.stage(at: Date()) == .arriving
        return TimelineView(.animation(paused: !arriving || !display.isVisible)) { context in
            let date = preview?.now ?? (model.isDemoSession ? model.currentTime : context.date)
            LockoutScreenView(
                scene: preview == nil ? scene : nil,
                date: preview == nil ? scene.timeline.wordsDate(at: date) : date,
                preview: preview,
                clockNamespace: clockTransition,
                safeInsets: safeInsets
            )
        }
        .environment(model)
        .environment(\.curfewBeat, preview == nil ? beat : nil)
        .opacity(isAmbient ? 0 : 1)
        .accessibilityHidden(isAmbient)
        .allowsHitTesting(interactive)
        .ignoresSafeArea()
    }

    var body: some View {
        GeometryReader { geometry in
            let skySize = HorizonGeometry.fullBleedSkySize(for: geometry.size)
            ZStack {
                TimelineView(.animation(
                    minimumInterval: !scene.isSettled
                        && scene.timeline.stage(at: Date()) == .arriving
                        ? 1.0 / 30 :
                        (reduceMotion || model.restAppearance.staticBackground ? 1 : 1.0 / 24),
                    paused: !display.isVisible || preview != nil
                )) { context in
                    let date = preview?.now
                        ?? (model.isDemoSession ? model.currentTime : context.date)
                    RestAmbientScene(
                        snapshot: sceneSnapshot,
                        date: date,
                        image: backgroundImage,
                        reduceMotion: reduceMotion,
                        reduceTransparency: reduceTransparency,
                        showsClock: isAmbient,
                        clockSize: max(20, min(geometry.size.width, geometry.size.height) * 0.10),
                        clockNamespace: clockTransition
                    ) { frame, drifts in
                        let resolved = lockFrame(fallback: frame, at: date)
                        let framed = isAmbient ? resolved : resolved.framedForInteractiveFloor()
                        let palette = HorizonPalette(model.restAppearance.palette)
                        HorizonSkyView(frame: framed, isDayRunning: drifts) { _ in
                            lockSkyHush(
                                for: framed, in: geometry.size, skySize: skySize,
                                at: date, palette: palette
                            )
                        }
                        .frame(width: skySize.width, height: skySize.height)
                        .frame(
                            width: geometry.size.width, height: geometry.size.height,
                            alignment: .top
                        )
                        .clipped()
                        .environment(\.areDisplaysAsleep, !display.isVisible)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
                .ignoresSafeArea()
                if !showsMorning {
                    lock
                        .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
                }
                if showsMorning {
                    morning(in: geometry.size)
                        .transition(CurfewMotion.contentTransition(reduceMotion: reduceMotion))
                }
                if preview == nil, beat.isSunrise || beat.isEvening {
                    leaveButton
                }
                Color.black.opacity(display.isVisible ? coverOpacity : 1)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .environment(\.horizonElevation, activeElevation)
            .environment(\.colorScheme, .dark)
        }
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: isAmbient
        )
        .animation(
            CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion),
            value: showsMorning
        )
        .animation(
            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion),
            value: beat.panel
        )
        .onAppear {
            if preview == nil {
                model.restRuntime.handoff.visibleHosts.insert(hostID)
            }
        }
        .onDisappear { model.restRuntime.handoff.visibleHosts.remove(hostID) }
        .task(id: model.restAppearance.ownedImageFilename) {
            let directory = model.restBackgroundDirectory
            let filename = model.restAppearance.ownedImageFilename
            let image = await Task.detached(priority: .userInitiated) {
                RestBackgroundImageStore(directory: directory).image(named: filename)
            }.value
            guard !Task.isCancelled else { return }
            backgroundImage = image
        }
        .onChange(of: content) { _, newContent in previousContent = newContent }
        .onChange(of: display.isVisible) { _, visible in
            if !visible {
                coverOpacity = 1
            }
        }
        .task(id: display.isVisible ? display.revealGeneration : -1) {
            await reveal()
        }
        .onChange(of: beat.scene) { oldScene, newScene in
            announceTransition(from: oldScene, to: newScene)
        }
    }

    /// Leaves by mouse as well as by Escape: a Mac whose keys stop arriving can
    /// still take a click, and one whose clicks are lost can still take the key.
    private var leaveButton: some View {
        HoldToConfirmButton(
            "Hold to leave", holdingLabel: "Keep holding",
            duration: EscapeHold.duration, size: .compact
        ) {
            model.leaveGate()
        }
        .coveringControl()
        .accessibilityHint("Hold this button or hold Escape to leave.")
        .accessibilityIdentifier("gate-leave")
        .padding(.bottom, CurfewSpacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var interactive: Bool {
        Self.acceptsInput(isPreview: preview != nil, isAmbient: beat.isAmbient, display: display)
    }

    /// Current elevation for glass tint harmonization across Lock, Sunrise, and Saver.
    private var activeElevation: Double {
        let now = preview?.now ?? model.currentTime
        return lockFrame(fallback: model.horizonFrame, at: now).elevation
    }

    /// The morning keeps its own constraint-based layout; the Sunrise gate owns its content.
    private func morning(in size: CGSize) -> some View {
        SunriseGateView(clockNamespace: clockTransition, safeInsets: safeInsets)
            .frame(width: size.width, height: size.height)
            .environment(model)
            .opacity(beat.isAmbient ? 0 : 1)
            .accessibilityHidden(beat.isAmbient)
            .allowsHitTesting(interactive)
    }
}

extension RestScreenView {
    /// The first sighting starts the shared arrival with no cover: the window
    /// already shows the sky the person was looking at. Later sightings, after
    /// sleep or a screen saver, fade in from black so a stale frame never shows.
    private func reveal() async {
        guard preview == nil, display.revealGeneration > 0, display.isVisible else { return }
        // A demo draws the scene on its own clock, which may stand still, so
        // its lock is shown settled rather than arriving: the same at any hour.
        if model.isDemoSession {
            scene.settle(at: model.currentTime)
            coverOpacity = 0
            return
        }
        let now = Date()
        if scene.timeline.stage(at: now) == .waitingToBeSeen
            || scene.timeline.stage(at: now) == .arriving {
            scene.seen(at: now, reduceMotion: reduceMotion)
            coverOpacity = 0
            let remaining = max(
                0,
                LockSceneTimeline.arrivalDuration(reduceMotion: reduceMotion)
                    - now.timeIntervalSince(scene.timeline.arrivalStart ?? now)
            )
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining))
                if !Task.isCancelled {
                    scene.markSettled()
                }
            }
            return
        }
        coverOpacity = 1
        do {
            try await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 200))
            try Task.checkCancellation()
            withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: reduceMotion)) {
                coverOpacity = 0
            }
        } catch {
            // A cancelled fade must not leave an awake display under black.
            if display.isVisible {
                coverOpacity = 0
            }
        }
    }
}

/// The lock's screen saver control. It appears only when it does something:
/// "Start the screen saver" when Curfew may hand off, or, outside the lock,
/// a way to set up Curfew's saver when that is what is missing. A saver that
/// is already running needs neither.
struct RestSaverControl: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        if model.canRestNow {
            QuietLockButton(title: "Screen saver", symbol: .lastNight) {
                model.restNow()
            }
            .accessibilityIdentifier("rest-now")
        } else if !model.isEnforcingLockout, let missing = model.restSaverMissing {
            QuietLockButton(title: Self.setupTitle(for: missing), symbol: .lastNight) {
                model.openRestScreenSetup()
            }
            .accessibilityIdentifier("rest-saver-setup")
        }
    }

    static func setupTitle(for missing: RestSaverChoice.Missing) -> String {
        switch missing {
        case .curfewSaverNotSelected: "Set up saver"
        case .curfewSaverNotProven: "Finish saver setup"
        }
    }
}
