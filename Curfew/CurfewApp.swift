import AppKit
import CurfewKit
import SwiftUI

/// Narrow seam exercised by `CurfewApp.init` on first launch. Separated
/// into a protocol so tests can assert the boot decisions (start
/// enforcement? show Getting Started?) without a SwiftUI app scene.
protocol AppCoordinating {
    /// Invoked once per launch on the main actor. `model` is the live
    /// `CurfewAppModel`; `shouldStartEnforcement` is the result of
    /// `CurfewLaunchBehavior.shouldStartEnforcement` applied to the
    /// current environment.
    @MainActor
    func handleInitialLaunch(
        model: CurfewAppModel,
        shouldStartEnforcement: Bool
    )
}

/// Production `AppCoordinating` — arms the tick loop (when the launch
/// policy allows) and opens Getting Started when the settings store
/// says first-launch setup hasn't been completed yet.
struct AppCoordinator: AppCoordinating {
    /// Concrete launch orchestration. Called from `CurfewApp.init`.
    @MainActor
    func handleInitialLaunch(
        model: CurfewAppModel,
        shouldStartEnforcement: Bool
    ) {
        // Appearance is left to the system: CurfewTheme resolves every colour
        // adaptively (Aqua / Dark Aqua), so the chrome follows Light/Dark Mode
        // automatically.
        // Open the audit stream before anything can transition, so the first
        // enforcement decision of the process has a line above it explaining
        // what state the app booted into. Skipped in the unit-test host: the
        // suite must never append to the user's real ~/Library/Logs/Curfew.
        if !RuntimeEnvironment.isUnitTestHost {
            AuditLog.bootstrap(stream: .app)
            model.recordAuditAppLaunched(enforcementArmed: shouldStartEnforcement)
        }

        // Always run the display clock so the countdown, sky, and health stay
        // live even when enforcement isn't armed (Debug `just dev`, pre-
        // onboarding, or Curfew off). Enforcement — the actual locking — stays
        // gated behind `start()` below, so a disarmed app is live but never
        // locks the Mac.
        model.beginDisplayClock()

        if shouldStartEnforcement {
            model.start()
        }

        if model.shouldOpenSettingsOnLaunch {
            model.showGettingStarted()
        }
    }
}

/// Both installed apps arm enforcement on ordinary launch. Curfew Dev uses
/// the staging services and retains its separate schedule consent. It arms
/// like Release despite being compiled with `DEBUG`, so
/// an authenticated remote lock cannot be accepted by its helper while the
/// app remains in display-only mode. Only loaded test runtimes are excluded.
enum CurfewLaunchBehavior {
    static let developmentBundleIdentifier = CurfewFlavor.development.bundleIdentifier

    /// Returns `true` when enforcement should arm at launch given the
    /// actual app identity and build configuration. Environment-only test
    /// markers cannot disarm a signed app.
    static func shouldStartEnforcement(
        environment: [String: String],
        isDebugBuild: Bool,
        bundleIdentifier: String? = nil,
        hasLoadedTestRuntime: Bool = false
    ) -> Bool {
        guard !hasLoadedTestRuntime else { return false }
        if isDebugBuild, bundleIdentifier != developmentBundleIdentifier {
            return environment["CURFEW_ENABLE_ENFORCEMENT"] == "1"
        }
        return true
    }

    #if DEBUG
        /// Resolves the demo-capture scenario from the environment, or `nil`
        /// when `CURFEW_DEMO_FIXTURE` is not set to `1`. Unknown scenario
        /// tokens fall back to `.overview`. Debug-only: Release builds neither
        /// compile nor honour this flag.
        static func demoScenario(
            environment: [String: String],
            bundleIdentifier: String? = Bundle.main.bundleIdentifier,
            isSignedBuild: Bool = DaemonSigningIdentity.current != nil
        ) -> DemoScenario? {
            guard !isSignedBuild else { return nil }
            guard environment["CURFEW_DEMO_FIXTURE"] == "1" else {
                return nil
            }
            let token = environment["CURFEW_DEMO_SCENARIO"] ?? ""
            return DemoScenario(rawValue: token) ?? .overview
        }
    #endif
}

/// SwiftUI app entry point. Composes the three scenes users interact
/// with (main window, menu-bar extra, Settings) and hangs the launch
/// coordinator off `init` so enforcement arms before the first frame.
@main
struct CurfewApp: App {
    /// The central app-state object; injected into every scene.
    @State private var model: CurfewAppModel
    /// App-scoped account onboarding state surviving Settings window lifecycle.
    @State private var accountEnrollment = AccountEnrollmentController.settingsController()
    /// Display sleep/wake monitor injected through SwiftUI environment.
    @State private var displayActivityState = DisplayActivityState.shared
    /// Sparkle wrapper driving the Check-for-Updates menu item.
    @State private var updater = CurfewUpdater()
    /// AppKit delegate seam. A no-op today; a later workflow hangs
    /// activation / wake re-assertion of the keyboard shield off it so a
    /// degraded lockout can recover when the user returns to the Mac.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private static let shouldStartEnforcementOnLaunch = CurfewLaunchBehavior.shouldStartEnforcement(
        environment: ProcessInfo.processInfo.environment,
        isDebugBuild: isDebugBuild,
        bundleIdentifier: Bundle.main.bundleIdentifier,
        hasLoadedTestRuntime: RuntimeEnvironment.hasLoadedTestRuntime
    )

    private static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// Forced colour scheme for demo/capture launches, or `nil` to follow the
    /// system. `CURFEW_DEMO_APPEARANCE=dark` pins dark so headless captures can
    /// grab dark-mode stills of a backgrounded window (where an
    /// `NSApplication.appearance` assignment doesn't reliably re-render). Only
    /// active in Debug demo launches; the shipping app always returns `nil` and
    /// follows Light/Dark Mode.
    private static var demoColorScheme: ColorScheme? {
        #if DEBUG
            let env = ProcessInfo.processInfo.environment
            guard CurfewLaunchBehavior.demoScenario(environment: env) != nil else {
                return nil
            }
            return env["CURFEW_DEMO_APPEARANCE"] == "dark" ? .dark : .light
        #else
            nil
        #endif
    }

    /// Exercises menu-bar-only launch in the unsigned UI fixture, matching a
    /// release launch where the main workspace has never been constructed.
    private static var demoStartsWithoutMainWindow: Bool {
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            return CurfewLaunchBehavior.demoScenario(environment: environment) != nil &&
                environment["CURFEW_DEMO_WITHOUT_MAIN_WINDOW"] == "1"
        #else
            false
        #endif
    }

    /// Constructs the app model, wires the `@State`-owned model, and defers
    /// the launch coordinator to the next run-loop spin so SwiftUI's
    /// first body evaluation completes before enforcement arms.
    init() {
        #if DEBUG
            if let scenario = CurfewLaunchBehavior.demoScenario(
                environment: ProcessInfo.processInfo.environment
            ) {
                let model = CurfewAppModel.demoModel()
                _model = State(wrappedValue: model)
                let demoAppearance: NSAppearance.Name =
                    ProcessInfo.processInfo.environment["CURFEW_DEMO_APPEARANCE"] == "dark"
                        ? .darkAqua
                        : .aqua
                DispatchQueue.main.async {
                    // Demo/capture builds only: pin a deterministic appearance so
                    // marketing screenshots don't depend on the capture machine's
                    // mode. Defaults to light; `CURFEW_DEMO_APPEARANCE=dark` pins
                    // dark so we can capture both. The shipping app itself follows
                    // the system — this pin is scoped to the demo fixture.
                    NSApplication.shared.appearance = NSAppearance(named: demoAppearance)
                    model.applyDemoScenario(scenario)
                }
                return
            }
        #endif

        let model = CurfewAppModel()
        _model = State(wrappedValue: model)

        // Hand the shared model to the AppKit delegate so it can re-assert
        // enforcement on app activation. Captured here and assigned on the next
        // run-loop spin alongside the launch coordinator, by which point the
        // delegate adaptor has produced its instance.
        let delegate = appDelegate
        DispatchQueue.main.async {
            delegate.model = model
            AppCoordinator().handleInitialLaunch(
                model: model,
                shouldStartEnforcement: Self.shouldStartEnforcementOnLaunch
            )
        }
    }

    /// Scene composition: main window + menu bar + Settings pane.
    var body: some Scene {
        Window("Curfew", id: MainWorkspaceSection.windowID) {
            MainWindowView()
                .environment(model)
                .environment(\.displayActivityState, displayActivityState)
                .appWindowRouting(using: model.appRouter)
                .disabled(model.privilegedHelperManager.repairInProgress)
                .frame(minWidth: 980, minHeight: 660)
                .onOpenURL { _ = model.handleIncomingURL($0) }
                .demoWindowSize(width: 1080, height: 720, minimumWidth: 980, minimumHeight: 660)
                .preferredColorScheme(Self.demoColorScheme)
        }
        .defaultSize(width: 1080, height: 720)
        .windowStyle(.hiddenTitleBar)
        #if DEBUG
            .defaultLaunchBehavior(Self.demoStartsWithoutMainWindow ? .suppressed : .presented)
        #endif
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheckForUpdates)
                }
            }

        MenuBarExtra {
            ContentView()
                .preferredColorScheme(Self.demoColorScheme)
                .environment(model)
                .environment(\.displayActivityState, displayActivityState)
                .onOpenURL { _ = model.handleIncomingURL($0) }
        } label: {
            // Morph between phase glyphs on change, and pulse when enforcement
            // is degraded so a silently-broken lockout draws the eye in the
            // menu bar. (Menu-bar symbol animation is best-effort; the glyph
            // itself always renders correctly.)
            Image(systemName: model.menuBarSymbolName)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, isActive: model.enforcementHealth != .active)
                .accessibilityLabel("Curfew\(CurfewFlavor.current.displaySuffix) status")
                .accessibilityIdentifier("curfew-status-item")
                .accessibilityValue(model.menuBarHeaderLine)
                .appWindowRouting(using: model.appRouter)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(accountEnrollment: accountEnrollment)
                .preferredColorScheme(Self.demoColorScheme)
                .environment(model)
                .environment(\.displayActivityState, displayActivityState)
                .appWindowRouting(using: model.appRouter)
                .frame(minWidth: 760, minHeight: 520)
                .onOpenURL { _ = model.handleIncomingURL($0) }
                .demoWindowSize(width: 860, height: 620, minimumWidth: 760, minimumHeight: 520)
        }

        // Suppressed at launch; setup is opened on request through any available
        // scene, and can dismiss itself without a main workspace window.
        Window("Set Up Curfew", id: CurfewAppModel.gettingStartedWindowID) {
            GettingStartedView()
                .environment(model)
                .environment(\.displayActivityState, displayActivityState)
                .appWindowRouting(using: model.appRouter)
                .preferredColorScheme(Self.demoColorScheme)
        }
        .defaultSize(width: 620, height: 430)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

/// AppKit application delegate for Curfew.
///
/// SwiftUI's `App` lifecycle owns launch and scene composition; the delegate's
/// one job is to re-assert enforcement when the user returns to the Mac. On app
/// activation it re-polls Accessibility trust + tap liveness and, when locked,
/// restarts the keyboard shield and re-fronts the lockout overlay so a degraded
/// lockout recovers. System wake is handled by the model's own
/// `NSWorkspace` observers (see `CurfewAppModel.startEnforcementReassertionObservers`).
///
/// The shared model is injected by `CurfewApp.init` after the scene graph is
/// constructed; it is `weak` so the delegate never keeps the model alive past
/// the app's own lifetime.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The live app model, injected by `CurfewApp`. `weak` so the delegate
    /// observes rather than owns the model.
    weak var model: CurfewAppModel?
    private let callbackRouter: any AccountOAuthCallbackRouting

    override convenience init() {
        self.init(callbackRouter: AccountOAuthCallbackRouter.shared)
    }

    init(callbackRouter: any AccountOAuthCallbackRouting) {
        self.callbackRouter = callbackRouter
        super.init()
    }

    /// Universal-link callbacks from another browser profile are accepted only
    /// for the exact pending claimed-HTTPS OAuth transaction.
    func application(_: NSApplication, open urls: [URL]) {
        for url in urls {
            if callbackRouter.route(url) || model?.handleLicenseActivationURL(url) == true {
                break
            }
        }
    }

    /// Claimed HTTPS links opened from another browser arrive as web-browsing
    /// activities, not as document or custom-scheme URLs.
    func application(
        _: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler _: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let callback = userActivity.webpageURL
        else { return false }
        return callbackRouter.route(callback)
    }

    /// AppKit calls this whenever Curfew becomes the active app — including the
    /// user clicking back into a Curfew window after being away. Re-assert
    /// enforcement so a lockout that degraded while we were in the background
    /// recovers. No-ops when not locked.
    func applicationDidBecomeActive(_ notification: Notification) {
        model?.reassertEnforcementIfNeeded()
        // Re-poll Accessibility trust immediately on return, so granting access
        // in System Settings and switching back clears the warning banner at
        // once rather than waiting up to a second for the display clock's tick.
        model?.refreshAccessibilityTrust()
    }

    /// Closes the audit trail on a normal quit. A launch with no preceding
    /// `app.terminating` is how a reader — and the privileged daemon — tells
    /// a crash or a force-quit from an ordinary exit.
    ///
    /// Takes the presence camera down first. The process exiting would release
    /// the device anyway, but doing it explicitly closes the
    /// `presence.camera_started` record with a matching stop, so the log
    /// always bounds the window the camera was on.
    func applicationWillTerminate(_ notification: Notification) {
        model?.shutDownPresence()
        model?.recordAuditAppTerminating()
    }
}
