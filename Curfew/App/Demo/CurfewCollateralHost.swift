import CurfewKit

#if DEBUG
    import AppKit
    import HypertextCollateral
    import SwiftUI

    /// Presents one demo surface for `hypertext collateral capture`.
    ///
    /// The matrix in `collateral/matrix.json` launches the demo fixture with a
    /// scenario and a clock; this host picks the window that scenario shows,
    /// sizes it, and tells the capture tool when it is ready. The lock and the
    /// warning are drawn in ordinary windows of their own, so a capture never
    /// covers a display, takes the keyboard or arms enforcement.
    ///
    /// Release builds do not contain it, and a signed build never has a session.
    @MainActor
    enum CurfewCollateralHost {
        /// The capture this launch is for, or `nil` for every other launch.
        static let session = makeSession(
            environment: ProcessInfo.processInfo.environment,
            isDemoFixture: RuntimeEnvironment.isDemoFixture
        )

        /// The date and time the capture shows, or `nil` outside a capture.
        static var clock: Date? {
            session?.clock
        }

        /// Whether the capture is dark, or `nil` outside a capture.
        static var isDark: Bool? {
            session?.appearance.isDark
        }

        /// The capture clock, or the wall clock outside a capture.
        static var now: Date {
            clock ?? Date()
        }

        private static var hasStarted = false
        private static var activity: NSObjectProtocol?
        private static var hostedWindow: NSWindow?

        /// A capture runs only on top of the demo fixture's isolated stores.
        static func makeSession(
            environment: [String: String], isDemoFixture: Bool
        ) -> CollateralSession? {
            guard isDemoFixture else { return nil }
            return CollateralSession.fromEnvironment(environment)
        }

        /// Shows `scenario`'s surface and runs the requested moment or story.
        static func run(model: CurfewAppModel, scenario: DemoScenario) {
            guard let session, !hasStarted else { return }
            hasStarted = true
            drawWindowsAsActive()
            turnOffWritingTools()
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical], reason: "Hypertext collateral capture"
            )
            Task {
                let surface = Surface(scenario: scenario)
                guard let window = await openWindow(for: surface, model: model, session: session)
                else {
                    session.signalDone(status: "error", error: "No window for \(scenario.rawValue)")
                    return
                }
                place(window, surface: surface, session: session)
                await holdSize(of: window, surface: surface, session: session)
                await session.pause(settleSeconds(for: surface, model: model, session: session))
                await clearFocus(in: window, surface: surface, session: session)
                if session.mode.isStory { hideButtons(of: window) }
                do {
                    try await registry(model: model, session: session)
                        .execute(session: session) { window.windowNumber }
                } catch {
                    // `execute` has already reported the failure to the capture tool.
                    NSLog("Curfew collateral failed: \(error)")
                }
            }
        }

        // MARK: Surfaces

        /// Which window a scenario is captured from.
        enum Surface: Equatable {
            case workspace
            case settings
            case setup
            /// The covering scene: the lock, the close-out or Sunrise.
            case covering
            case notice

            init(scenario: DemoScenario) {
                self = switch scenario {
                case .overview, .configuration, .thisWeek, .menuBar, .backgroundEnforcement:
                    .workspace
                case .settings: .settings
                case .gettingStarted: .setup
                case .warning, .earlyWarning: .notice
                case .lockout, .reel: .covering
                }
            }

            /// The start of the SwiftUI window's identifier, for the windows
            /// the app opens itself.
            var windowIdentifier: String? {
                switch self {
                case .workspace: MainWorkspaceSection.windowID
                case .settings: "com_apple_SwiftUI_Settings_window"
                case .setup: CurfewAppModel.gettingStartedWindowID
                case .covering, .notice: nil
                }
            }

            /// The content size for the matrix's named window sizes.
            func size(named name: String?) -> CGSize? {
                let sizes: (regular: CGSize, minimum: CGSize)
                switch self {
                case .workspace:
                    sizes = (CGSize(width: 1080, height: 720), CGSize(width: 980, height: 660))
                case .settings:
                    sizes = (CGSize(width: 860, height: 620), CGSize(width: 760, height: 520))
                case .setup:
                    sizes = (GettingStartedLayout.windowSize, GettingStartedLayout.contentMinimum)
                case .covering: return CGSize(width: 1440, height: 900)
                case .notice: return nil
                }
                return name == "minimum" ? sizes.minimum : sizes.regular
            }
        }

        private static func openWindow(
            for surface: Surface, model: CurfewAppModel, session: CollateralSession
        ) async -> NSWindow? {
            switch surface {
            case .covering:
                hostedWindow = coveringWindow(model: model)
            case .notice:
                hostedWindow = noticeWindow(model: model)
            case .workspace, .settings, .setup:
                break
            }
            if let hostedWindow { return hostedWindow }
            guard let identifier = surface.windowIdentifier else { return nil }
            for _ in 0 ..< 200 {
                if let window = NSApp.windows.first(where: {
                    $0.identifier?.rawValue.hasPrefix(identifier) == true
                }) {
                    return window
                }
                await session.pause(0.05)
            }
            return nil
        }

        /// The covering scene in one borderless window the size of a laptop
        /// display. The stage's own windows cover every display above
        /// everything else, so a capture never uses them.
        private static func coveringWindow(model: CurfewAppModel) -> NSWindow {
            let display = DisplayReveal()
            display.isVisible = true
            let scene = LockScene()
            scene.settle(at: model.currentTime)
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 1440, height: 900),
                styleMask: [.borderless], backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: RestScreenView(model: model, display: display, scene: scene)
                    .curfewTheme(model)
            )
            return window
        }

        /// The warning in its real panel, at an ordinary window's level.
        private static func noticeWindow(model: CurfewAppModel) -> NSWindow {
            let state = WarningNoticeState()
            state.apply(model.warningNoticeRequest)
            let window = DuskNoticeLayer.makeWindow(frame: .zero, screen: nil, state: state)
            window.level = .normal
            let height = window.contentView?.fittingSize.height ?? DuskNoticeLayer.size.height
            window.setContentSize(CGSize(width: DuskNoticeLayer.size.width, height: height))
            return window
        }

        /// The display with the most pixels per point, the first one on a tie.
        /// A window records at its display's scale, and the main display can be
        /// an ordinary monitor beside a Retina one.
        static func sharpest<Display>(
            of displays: [Display], scale: (Display) -> CGFloat
        ) -> Display? {
            displays.max { scale($0) < scale($1) }
        }

        private static func center(_ window: NSWindow) {
            guard let screen = sharpest(of: NSScreen.screens, scale: \.backingScaleFactor) else {
                window.center()
                return
            }
            let area = screen.visibleFrame
            window.setFrameOrigin(NSPoint(
                x: (area.midX - window.frame.width / 2).rounded(),
                y: (area.midY - window.frame.height / 2).rounded()
            ))
        }

        /// Sizes and orders the window without activating Curfew.
        private static func place(
            _ window: NSWindow, surface: Surface, session: CollateralSession
        ) {
            if let size = contentSize(for: surface, session: session) {
                window.setContentSize(size)
            }
            if surface != .notice {
                window.appearance = NSAppearance(
                    named: session.appearance.isDark ? .darkAqua : .aqua
                )
            }
            center(window)
            window.hidesOnDeactivate = false
            // A pointer resting over the window must not open hover details.
            window.ignoresMouseEvents = true
            window.collectionBehavior.remove(.canJoinAllSpaces)
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.orderFrontRegardless()
            for name in [NSWindow.didBecomeMainNotification, NSWindow.didBecomeKeyNotification] {
                NotificationCenter.default.post(name: name, object: window)
            }
            window.displayIfNeeded()
        }

        /// Makes every window draw as the active one, in full color, although a
        /// capture never activates Curfew. AppKit asks these getters how to draw
        /// a window; the private ones are skipped if macOS no longer has them.
        private static func drawWindowsAsActive() {
            let isActive: @convention(block) (AnyObject) -> Bool = { _ in true }
            for name in [
                "isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance",
                "_hasActiveAppearance", "_hasActiveControls"
            ] {
                guard let getter = class_getInstanceMethod(
                    NSWindow.self, NSSelectorFromString(name)
                ) else { continue }
                method_setImplementation(getter, imp_implementationWithBlock(isActive))
            }
        }

        private static func contentSize(
            for surface: Surface, session: CollateralSession
        ) -> CGSize? {
            let name = session.environment["HYPERTEXT_COLLATERAL_WINDOW"]
            return session.windowSize ?? surface.size(named: name)
        }

        /// SwiftUI gives a scene's window its default size shortly after the
        /// window first appears, which undoes the size a capture asked for.
        private static func holdSize(
            of window: NSWindow, surface: Surface, session: CollateralSession
        ) async {
            guard let size = contentSize(for: surface, session: session) else { return }
            for _ in 0 ..< 10 {
                await session.pause(0.1)
                if window.contentRect(forFrameRect: window.frame).size != size {
                    window.setContentSize(size)
                    center(window)
                }
            }
        }

        /// AppKit gives an ordinary window's first control the keyboard, and
        /// which one it picks differs between launches. Focus opens a chart's
        /// details and selects a time field, so a capture shows none. The lock
        /// and setup place their own cursor, which belongs in the picture.
        private static func clearFocus(
            in window: NSWindow, surface: Surface, session: CollateralSession
        ) async {
            guard surface == .workspace || surface == .settings else { return }
            window.makeFirstResponder(nil)
            await session.pause(0.4)
        }

        /// Setup's screens arrive with their sky, and its welcome first plays
        /// a day. A still waits for them; a story records them.
        private static func settleSeconds(
            for surface: Surface, model: CurfewAppModel, session: CollateralSession
        ) -> Double {
            guard surface == .setup, !session.mode.isStory else { return 1 }
            let isWelcome = model.loadSetupFlow().currentStep == .welcome
            return isWelcome ? SetupSky.Intro.duration + 2.5 : 2.5
        }
    }

    // MARK: System marks

    extension CurfewCollateralHost {
        /// macOS covers the buttons of a window being recorded with its purple
        /// sharing badge, and draws no badge when they are hidden.
        static func hideButtons(of window: NSWindow) {
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(kind)?.isHidden = true
            }
        }

        /// An empty answer gets a Writing Tools button in a window of its own,
        /// which a capture includes. It opens with the text field and stays, so
        /// this has to run before any window does.
        static func turnOffWritingTools() {
            guard let getter = class_getInstanceMethod(
                NSTextView.self, #selector(getter: NSTextView.writingToolsBehavior)
            ) else { return }
            let isOff: @convention(block) (AnyObject) -> Int = { _ in
                NSWritingToolsBehavior.none.rawValue
            }
            method_setImplementation(getter, imp_implementationWithBlock(isOff))
        }
    }

    // MARK: Moments and stories

    extension CurfewCollateralHost {
        static let firstSetupStory = "first-setup"
        static let overrideStory = "override-wait"

        private static func registry(
            model: CurfewAppModel, session: CollateralSession
        ) -> CollateralRegistry {
            let registry = CollateralRegistry()
            // The scenario has already prepared the model, so every still in
            // the matrix is ready as soon as its window is.
            if case .moment(let id, _) = session.mode {
                registry.moment(id) { _ in }
            }
            registry.story(firstSetupStory) { _ in
                await SetupCaptureCue.shared.play()
            }
            registry.story(overrideStory) { active in
                await playOverride(model: model, session: active)
            }
            return registry
        }

        /// At night, asking for more time: the reason, then the wait.
        private static func playOverride(
            model: CurfewAppModel, session: CollateralSession
        ) async {
            let started = Date()
            let ticking = Task {
                while !Task.isCancelled {
                    model.currentTime = session.clock
                        .addingTimeInterval(Date().timeIntervalSince(started))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            defer { ticking.cancel() }
            await session.pause(2.5)
            session.beat("locked")
            withAnimation(.easeInOut(duration: 0.3)) { model.beginOverrideRequest() }
            await session.pause(1.4)
            session.beat("asked-why")
            await session.type(DemoFixture.overrideReason, charactersPerSecond: 20) {
                model.overrideReasonDraft = $0
            }
            await session.pause(1)
            session.beat("reason-given")
            await session.pause(4)
            session.beat("waiting")
        }
    }

    /// Lines setup's walkthrough up with the recorder: it starts once the
    /// recorder is running, marks each screen, and the recording ends with it.
    @MainActor
    final class SetupCaptureCue {
        static let shared = SetupCaptureCue()

        private var isPlaying = false
        private var isFinished = false

        func play() async {
            isPlaying = true
            while !isFinished, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }

        /// Returns at once when setup is not being recorded for collateral.
        func waitForRecorder() async {
            guard CurfewCollateralHost.session?.mode.isStory == true else { return }
            while !isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }

        func beat(_ id: String) {
            CurfewCollateralHost.session?.beat(id)
        }

        func finish() {
            isFinished = true
        }
    }
#endif

extension CurfewAppModel {
    /// Whether Curfew's surfaces speak as though it is on. A collateral
    /// capture shows the working state while enforcement itself stays off;
    /// everywhere else this is ``isEnforcementRunning``.
    var presentsEnforcement: Bool {
        #if DEBUG
            isEnforcementRunning || (isDemoSession && CurfewCollateralHost.session != nil)
        #else
            isEnforcementRunning
        #endif
    }
}
