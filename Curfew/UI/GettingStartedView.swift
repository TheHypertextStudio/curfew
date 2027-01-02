import AppKit
import CurfewKit
import SwiftUI

/// First-run setup, hosted by the `getting-started` window.
///
/// The opening fills the window: a work day ends, the Mac in the room locks,
/// and the first choice is to sign in or use this Mac only. After it, every
/// screen in ``FirstRunStep/order`` asks one thing on the ground under a
/// horizon: when this Mac is locked, the questions, the Accessibility grant,
/// which commits setup, the warnings, restarts, and tools that start work
/// blocks, then when the next curfew is. A small Mac on the horizon shows what
/// each choice does.
///
/// Progress is saved on every step change so setup reopens where the person
/// left it until it is walked through to the end.
struct GettingStartedView: View {
    @Environment(CurfewAppModel.self) var model
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    @State var flow: FirstRunFlow
    @State var hasLoaded: Bool
    @State var draft: SetupScheduleDraft?
    @State var account: AccountEnrollmentController?
    @State var opensAtLogin = true
    @State var showsMenuBarIcon = true
    @State var notificationStatus: SetupPermissionStatus
    @State var dragHelper: AccessibilityDragHelper?
    @State var waitingForAccess = false
    @State var movingOn = false
    @State var preview: LockPreviewController?
    @State var confirmingImmediateLock = false
    @State var signedIn = false
    @State var opening: SetupOpening
    @State var openingTask: Task<Void, Never>?
    @State var story: SetupSkyStory
    @State var arrivalDelay = 0.0
    /// The questions the small Mac shows: the ones touched last.
    @State var questionGate = ReflectionGate.evening
    /// Which warning the small Mac has reached.
    @State var warningBeat = 0

    /// `nil` uses the system; fixed values serve snapshots.
    let notifications: (any NotificationPermissionProviding)?
    /// `nil` uses the app's account enrollment, the same one Settings uses.
    let makeAccount: (@MainActor () -> AccountEnrollmentController)?
    let now: () -> Date
    /// A fixed flow is a still picture: the opening rests and nothing sweeps.
    let isLive: Bool

    /// - Parameters:
    ///   - flow: A fixed cursor for snapshots; `nil` loads saved progress.
    ///   - notifications: Reads and requests notification permission.
    ///   - notificationStatus: The status shown before the first read.
    init(
        flow: FirstRunFlow? = nil,
        notifications: (any NotificationPermissionProviding)? = nil,
        notificationStatus: SetupPermissionStatus = .notAsked,
        makeAccount: (@MainActor () -> AccountEnrollmentController)? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        let start = flow ?? FirstRunFlow()
        self.makeAccount = makeAccount
        self.isLive = flow == nil
        _flow = State(initialValue: start)
        _hasLoaded = State(initialValue: flow != nil)
        _notificationStatus = State(initialValue: notificationStatus)
        _opening = State(initialValue: start.currentStep == .account ? .resting : .gone)
        _story = State(initialValue: SetupSkyStory(restingOn: start.currentStep))
        self.notifications = notifications
        self.now = now
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                SetupSkyBackdrop(story: story)
                VStack(spacing: 0) {
                    horizonStage
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height * SetupSky.horizon, alignment: .bottom
                        )
                        .clipped()
                    // The ground is dark at every hour, so its controls are too.
                    screen
                        .frame(maxHeight: .infinity)
                        .environment(\.colorScheme, .dark)
                }
                .accessibilityHidden(opening != .gone)
                if opening != .gone {
                    SetupOpeningView(
                        opening: opening, voicePack: model.restAppearance.voicePack,
                        night: draftBinding.wrappedValue.openingNight, animates: animates,
                        skip: skipOpening
                    ) {
                        accountChoices
                    }
                    .transition(.opacity)
                }
            }
            .environment(\.setupMetrics, SetupMetrics.window(proxy.size))
        }
        .transaction { transaction in
            guard !isLive else { return }
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        // Setup is measured from the whole window, title bar included, so the
        // areas the contrast tests sample are exact.
        .ignoresSafeArea()
        .frame(
            minWidth: GettingStartedLayout.contentMinimum.width,
            minHeight: GettingStartedLayout.contentMinimum.height
        )
        .background { GettingStartedDefaultWindowSize(size: GettingStartedLayout.windowSize) }
        .foregroundStyle(GettingStartedPalette.ink)
        .tint(GettingStartedPalette.ink)
        .task {
            load()
            #if DEBUG
                await runCaptureWalkthrough()
            #endif
        }
        .task(id: warningLoop) { await playWarnings() }
        .onDisappear {
            openingTask?.cancel()
            dragHelper?.stop()
            preview?.dismiss()
        }
        .onChange(of: flow.currentStep) { _, step in stepChanged(to: step) }
        .onChange(of: model.isAccessibilityTrusted) { _, trusted in
            flow.updateAccessibilityGranted(trusted)
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in
            refreshPermissions()
        }
        .alert(GettingStartedCopy.immediateLockTitle, isPresented: $confirmingImmediateLock) {
            Button(GettingStartedCopy.immediateLockConfirm, role: .destructive) {
                continueFromPermissions(confirmedImmediateLock: true)
            }
            Button(GettingStartedCopy.immediateLockCancel, role: .cancel) {
                change { flow.changeSchedule() }
            }
        } message: {
            Text(GettingStartedCopy.immediateLockMessage)
        }
    }

    /// What stands above the horizon: the week, or the small Mac.
    private var horizonStage: some View {
        ZStack(alignment: .bottom) {
            if flow.currentStep == .schedule {
                SetupSchedulePicker(draft: draftBinding)
                    .transition(.setupArrival(delay: arrivalDelay + 0.1, animates: animates))
            }
            SetupMacView(
                scene: SetupMacScene.scene(for: flow.currentStep, inputs: macInputs),
                voicePack: model.restAppearance.voicePack,
                curfew: nextCurfew ?? SetupClock.date(minutes: 22 * 60),
                unlock: nextUnlock ?? SetupClock.date(minutes: 6 * 60),
                animates: animates
            )
        }
    }

    private var screen: some View {
        GettingStartedScaffold(
            step: flow.currentStep,
            headline: headline,
            back: backAction,
            secondary: opening == .gone || opening == .leaving ? secondaryAction : nil,
            primary: opening == .gone || opening == .leaving ? primaryAction : nil,
            delay: arrivalDelay,
            animates: animates
        ) {
            content
        }
    }
}

// MARK: The opening and the sky

extension GettingStartedView {
    var animates: Bool {
        isLive && !reduceMotion
    }

    func load() {
        if !hasLoaded {
            hasLoaded = true
            flow = model.loadSetupFlow()
            story = SetupSkyStory(restingOn: flow.currentStep)
            opening = flow.currentStep == .account ? .resting : .gone
        }
        if draft == nil {
            draft = model.setupScheduleDraft
        }
        if !model.isDemoSession {
            model.refreshAccessibilityTrust()
            model.privilegedHelperManager.refreshStatus()
        }
        opensAtLogin = model.opensAtLogin
        showsMenuBarIcon = model.showsMenuBarIcon
        if account == nil {
            account = (makeAccount ?? { AccountEnrollmentController.settingsController() })()
        }
        flow.updateAccessibilityGranted(model.isAccessibilityTrusted)
        refreshPermissions()
        stepChanged(to: flow.currentStep, announce: false)
        if flow.currentStep == .account, animates {
            playOpening()
        }
    }

    /// Every move between screens goes through here, so the sky sets off for
    /// the next screen's hour in the same update that swaps the screen.
    func change(_ update: () -> Void) {
        let before = flow.currentStep
        withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
            arrivalDelay = 0
            update()
            let after = flow.currentStep
            guard before != after else { return }
            story.move(to: after, at: Date(), animated: animates)
            if after == .account {
                opening = .resting
            }
        }
    }

    /// Plays the room: the choices arrive once its Mac has locked, and the
    /// light goes on changing behind them until the end.
    private func playOpening() {
        let start = Date()
        opening = .playing(since: start)
        openingTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(SetupOpening.choicesArrive))
            guard !Task.isCancelled else { return }
            withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
                opening = .settling(since: start)
            }
            try? await Task.sleep(
                for: .seconds(SetupOpening.duration - SetupOpening.choicesArrive)
            )
            guard !Task.isCancelled else { return }
            withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
                opening = .resting
            }
        }
    }

    private func skipOpening() {
        openingTask?.cancel()
        withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
            opening = .resting
        }
    }

    /// Through the Mac's screen into its night, where the first question is.
    func leaveAccount() {
        guard flow.currentStep == .account else { return }
        openingTask?.cancel()
        story = SetupSkyStory(restingOn: .schedule)
        arrivalDelay = animates ? SetupOpening.nextScreenArrives : 0
        withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
            flow.leaveAccount()
            opening = animates ? .leaving : .gone
        }
        guard animates else { return }
        openingTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(SetupOpening.leaveDuration))
            guard !Task.isCancelled else { return }
            withAnimation(CurfewMotion.animation(.sceneTransition, reduceMotion: !animates)) {
                opening = .gone
            }
        }
    }
}

// MARK: The small Mac

extension GettingStartedView {
    var nextCurfew: Date? {
        model.nextCurfew(after: now(), usesWeeklySchedule: usesWeeklySchedule)
    }

    var nextUnlock: Date? {
        model.nextUnlock(after: now(), usesWeeklySchedule: usesWeeklySchedule)
    }

    private var macInputs: SetupMacInputs {
        let questions = model.reflectionConfiguration
        return SetupMacInputs(
            isAccessibilityGranted: flow.isAccessibilityGranted,
            gate: questionGate,
            eveningPrompts: questions.eveningEnabled ? questions.eveningPrompts : [],
            morningPrompts: questions.morningEnabled ? questions.morningPrompts : [],
            warnings: model.settings.warningIntervals,
            beat: warningBeat,
            showsMenuBarIcon: showsMenuBarIcon,
            startsWorkBlocks: model.taskBrowserEnforcement.viewModel.docketAuthorization.isHealthy
                || model.browserNativeRuntime.workBlocks.calendarID != nil
        )
    }

    /// Starts the warnings over whenever the screen or the choice changes.
    private var warningLoop: [Int] {
        [flow.currentStep.rawValue] + WarningPreset.minutes(model.settings.warningIntervals)
    }

    private func playWarnings() async {
        warningBeat = 0
        guard flow.currentStep == .warnings, animates else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            warningBeat += 1
        }
    }
}
