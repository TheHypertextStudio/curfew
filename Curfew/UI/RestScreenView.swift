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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var backgroundImage: CGImage?
    @State private var hostID = UUID()
    @Namespace private var clockTransition
    @State private var coverOpacity: Double
    @State private var previousContent: RestContentState

    init(
        model: CurfewAppModel, display: DisplayReveal, scene: LockScene,
        preview: RestScreenPreview? = nil, stage: StagePresentation? = nil
    ) {
        self.model = model
        self.display = display
        self.scene = scene
        self.preview = preview
        self.stage = stage
        _coverOpacity = State(initialValue: display.isVisible || preview != nil ? 0 : 1)
        _previousContent = State(
            initialValue: preview == nil ? (stage?.beat ?? model.beat).restContent : .quiet
        )
    }

    /// The covering beat this scene draws.
    private var beat: CurfewBeat {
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

    private var showsMorning: Bool {
        preview == nil && beat.isSunrise
    }

    /// Whether the scene shows the screen saver's clock instead of the lock.
    private var isAmbient: Bool {
        preview.map { $0.subject == .screenSaver } ?? beat.isAmbient
    }

    private var clockDesign: Font.Design {
        model.restAppearance.clockStyle.fontDesign
    }

    var sceneSnapshot: RestSceneSnapshot {
        if let preview {
            return RestSceneSnapshot(
                version: 1, expiresAt: .distantFuture, appearance: model.restAppearance,
                lockDate: preview.curfew, unlockDate: preview.unlock
            )
        }
        let interval = model.reflectionState.scheduledInterval
        let candidate = interval?.end
        let unlock = candidate == .distantFuture ? nil : candidate
        return RestSceneSnapshot(
            version: 1,
            expiresAt: unlock?.addingTimeInterval(3600) ?? model.currentTime
                .addingTimeInterval(300),
            appearance: model.restAppearance,
            lockDate: interval.map { scene.anchoredCurfew($0.start) },
            unlockDate: unlock
        )
    }

    /// The lock's sky at `date`: the night the lock shows, reached from the
    /// sky the person was looking at over the arrival's first seconds. On
    /// Sunrise, always resolve from the live morning/daytime Horizon moment so
    /// waking late or relaunching never falls back to a midnight moon sky.
    func lockFrame(fallback: HorizonFrame, at date: Date) -> HorizonFrame {
        if let preview {
            return preview.frame
        }
        if showsMorning {
            var moment = model.horizonMoment()
            moment.now = date
            return moment.frame
        }
        var moment = model.horizonMoment()
        moment.now = date
        moment.curfew = scene.anchoredCurfew(moment.curfew)
        guard date >= moment.curfew, date < moment.nextUnlock else { return fallback }
        let night = LockSceneSky.frame(for: moment)
        let start = scene.startingFrame ?? night
        return LockSceneSky.blend(start, night, amount: scene.timeline.sky(at: date))
    }

    /// The lock's words and controls, beside the sky rather than inside its
    /// per-frame timeline, so a sky frame never redraws the close-out or the
    /// override composer while someone types in them. Their own timeline runs
    /// only while the arrival plays.
    private var lock: some View {
        let arriving = preview == nil && scene.timeline.stage(at: Date()) == .arriving
        return TimelineView(.animation(paused: !arriving || !display.isVisible)) { context in
            let date = preview?.now ?? (model.isDemoSession ? model.currentTime : context.date)
            LockoutScreenView(
                scene: preview == nil ? scene : nil,
                date: preview == nil ? scene.timeline.wordsDate(at: date) : date,
                preview: preview
            )
        }
        .environment(model)
        .environment(\.curfewBeat, preview == nil ? beat : nil)
        .opacity(isAmbient ? 0 : 1)
        .accessibilityHidden(isAmbient)
        .allowsHitTesting(interactive)
        .ignoresSafeArea()
    }

    private var morningClock: some View {
        Text(model.currentTime, style: .time)
            .font(.system(size: 64, weight: .semibold, design: clockDesign))
            .monospacedDigit()
            .foregroundStyle(SundownPalette.warmWhite)
            .matchedGeometryEffect(id: "rest-clock", in: clockTransition)
            .accessibilityIdentifier("rest-clock")
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                TimelineView(.animation(
                    minimumInterval: scene.timeline.stage(at: Date()) == .arriving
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
                        let palette = HorizonPalette(model.restAppearance.palette)
                        HorizonSkyView(frame: resolved, isDayRunning: drifts) { size in
                            lockSkyHush(for: resolved, in: size, at: date, palette: palette)
                        }
                        .environment(\.areDisplaysAsleep, !display.isVisible)
                    }
                }
                .ignoresSafeArea()
                if !showsMorning {
                    lock
                }
                if showsMorning {
                    morning(in: geometry.size)
                }
                if preview == nil, beat.isSunrise || beat.isEvening {
                    leaveButton
                }
                Color.black.opacity(display.isVisible ? coverOpacity : 1)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeInOut(duration: motion.layoutDuration), value: isAmbient)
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
    }

    /// Leaves by mouse as well as by Escape: a Mac whose keys stop arriving can
    /// still take a click, and one whose clicks are lost can still take the key.
    private var leaveButton: some View {
        HoldToConfirmButton(
            "Hold here or hold Esc to leave", holdingLabel: "Keep holding",
            duration: EscapeHold.duration, size: .compact
        ) {
            model.leaveGate()
        }
        .coveringControl()
        .accessibilityIdentifier("gate-leave")
        .padding(.bottom, CurfewSpacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var interactive: Bool {
        Self.acceptsInput(isPreview: preview != nil, isAmbient: beat.isAmbient, display: display)
    }

    /// Input never waits on the reveal: a reveal that fails to run may leave
    /// the arrival unplayed, but it must not leave a gate that ignores clicks.
    static func acceptsInput(isPreview: Bool, isAmbient: Bool, display _: DisplayReveal) -> Bool {
        !isPreview && !isAmbient
    }

    /// The morning keeps its own layout; the Sunrise gate owns its content.
    private func morning(in size: CGSize) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Spacer(minLength: 0)
                if !beat.isAmbient {
                    morningClock
                }
                SunriseGateView()
                    .transition(.opacity.combined(with: .offset(y: motion.translation)))
                    .animation(
                        .easeOut(duration: motion.contentDuration)
                            .delay(choreography.contentDelay), value: content
                    )
                Spacer(minLength: 0)
            }
            .padding(CurfewSpacing.xLarge)
            .frame(maxWidth: .infinity, minHeight: size.height)
        }
        .scrollIndicators(.hidden)
        .environment(model)
        .opacity(beat.isAmbient ? 0 : 1)
        .accessibilityHidden(beat.isAmbient)
        .allowsHitTesting(interactive)
    }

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
            return
        }
        coverOpacity = 1
        do {
            try await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 200))
            try Task.checkCancellation()
            withAnimation(.easeOut(duration: motion.revealDuration)) {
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

extension RestScreenView {
    /// Computes the Horizon hush for the active lockout text regions so bright
    /// horizon glow and overlapping celestial discs stay legible behind the
    /// clock, headline, unlock line, supporting notice, or open panel.
    func lockSkyHush(
        for frame: HorizonFrame, in size: CGSize, at date: Date, palette: HorizonPalette
    ) -> HorizonHush {
        guard !isAmbient, !showsMorning else { return .none }
        let isCompact = preview == nil && beat.panel != .none
        let lockContent = LockScreenContent.resolve(
            status: preview.map { .lockedUntil($0.unlock) } ?? model.restRestrictionStatus,
            now: date,
            leadMinutes: model.restAppearance.sunriseLeadMinutes,
            voice: model.voice
        )
        let layout = LockTextLayout.resolve(
            size: size,
            content: LockTextContent(
                clock: LockClockText.numerals(date),
                period: LockClockText.period(date),
                headline: lockContent.headline,
                line: lockContent.line
            ),
            compact: isCompact
        )
        let (block, needs) = layout.textRegions(in: size, compact: isCompact)
        return HorizonLegibility.hush(
            for: frame, size: size, block: block, needs: needs, palette: palette
        )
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
            QuietLockButton(title: "Start the screen saver", symbol: .lastNight) {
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
        case .curfewSaverNotSelected: "Set up Curfew's screen saver"
        case .curfewSaverNotProven: "Finish setting up Curfew's screen saver"
        }
    }
}
