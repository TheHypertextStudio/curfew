import AppKit
import ServiceManagement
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
        // The sundown palette is a warm light design; pin the app to a light
        // appearance so the chrome (sidebar, title bar) stays consistent with it
        // rather than splitting light/dark when the system is in Dark Mode.
        NSApplication.shared.appearance = NSAppearance(named: .aqua)

        // Open the audit stream before anything can transition, so the first
        // enforcement decision of the process has a line above it explaining
        // what state the app booted into. Skipped in the unit-test host: the
        // suite must never append to the user's real ~/Library/Logs/Curfew.
        if !RuntimeEnvironment.isUnitTestHost {
            AuditLog.bootstrap(stream: .app)
            model.recordAuditAppLaunched(enforcementArmed: shouldStartEnforcement)
        }

        if shouldStartEnforcement {
            model.start()
        }

        if model.shouldOpenSettingsOnLaunch {
            model.showGettingStarted()
        }
    }
}

/// Policy for whether the app arms enforcement on launch. Debug builds
/// stay disarmed unless explicitly opted in via `CURFEW_ENABLE_ENFORCEMENT=1`
/// so development doesn't accidentally lock the developer out. Release
/// builds always arm — `CURFEW_SKIP_ENFORCEMENT=1` is honored only in
/// Debug. Once a binary is notarised and distributed, a user-controllable
/// env var must not be able to disable the lockout: that would be a
/// trivial bypass. CI smoke tests that need to launch without enforcement
/// use Debug builds (or a dedicated launch argument the harness controls).
enum CurfewLaunchBehavior {
    static func isBackgroundLaunch(arguments: [String]) -> Bool {
        arguments.contains("--background")
    }

    /// Returns `true` when enforcement should arm at launch given the
    /// current environment and build configuration.
    static func shouldStartEnforcement(
        environment: [String: String],
        isDebugBuild: Bool
    ) -> Bool {
        if isDebugBuild {
            return environment["CURFEW_ENABLE_ENFORCEMENT"] == "1"
        }
        return true
    }

    #if DEBUG
        /// Resolves the demo-capture scenario from the environment, or `nil`
        /// when `CURFEW_DEMO_FIXTURE` is not set to `1`. Unknown scenario
        /// tokens fall back to `.overview`. Debug-only: Release builds neither
        /// compile nor honour this flag.
        static func demoScenario(environment: [String: String]) -> DemoScenario? {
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
    @StateObject private var model: CurfewAppModel
    /// Sparkle wrapper driving the Check-for-Updates menu item.
    @StateObject private var updater = CurfewUpdater()
    /// AppKit delegate seam. A no-op today; a later workflow hangs
    /// activation / wake re-assertion of the keyboard shield off it so a
    /// degraded lockout can recover when the user returns to the Mac.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private static let backgroundLaunch = CurfewLaunchBehavior.isBackgroundLaunch(
        arguments: ProcessInfo.processInfo.arguments
    )

    private static let shouldStartEnforcementOnLaunch = CurfewLaunchBehavior.shouldStartEnforcement(
        environment: ProcessInfo.processInfo.environment,
        isDebugBuild: isDebugBuild
    )

    private static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// Constructs the app model, wires the `@StateObject`, and defers
    /// the launch coordinator to the next run-loop spin so SwiftUI's
    /// first body evaluation completes before enforcement arms.
    init() {
        #if CURFEW_STAGING
            if ProcessInfo.processInfo.arguments.contains("--register-background-service-staging") {
                guard CurfewFlavor.current == .development else { exit(64) }
                let manager = BackgroundServiceManager()
                manager.register()
                print(manager.statusLine)
                if let error = manager.lastError {
                    fputs("\(error)\n", stderr)
                }
                exit(manager.isEnabled ? 0 : 1)
            }
        #endif
        if ProcessInfo.processInfo.arguments.contains("--unregister-background-service") {
            do {
                try BackgroundServiceManager().unregister()
                exit(0)
            } catch {
                fputs(
                    "Curfew could not stop background recovery: \(error.localizedDescription)\n",
                    stderr
                )
                exit(1)
            }
        }
        #if DEBUG
            if let scenario = CurfewLaunchBehavior.demoScenario(
                environment: Self.demoEnvironment
            ) {
                let model = CurfewAppModel
                    .demoModel(backgroundEnforcement: scenario == .backgroundEnforcement)
                _model = StateObject(wrappedValue: model)
                let delegate = appDelegate
                DispatchQueue.main.async {
                    delegate.model = model
                    // The demo branch returns before `AppCoordinator` runs, so
                    // pin the light appearance here too — otherwise demo/capture
                    // builds follow the system into Dark Mode and the warm "paper
                    // sanctuary" chrome renders dark, unlike the shipping app.
                    NSApplication.shared.appearance = NSAppearance(named: .aqua)
                    model.applyDemoScenario(scenario)
                }
                return
            }
        #endif

        let model = CurfewAppModel()
        _model = StateObject(wrappedValue: model)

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

    #if DEBUG
        private static var demoEnvironment: [String: String] {
            var environment = ProcessInfo.processInfo.environment
            #if CURFEW_STAGING
                if ProcessInfo.processInfo.arguments.contains("--supervisor-acceptance") {
                    environment["CURFEW_DEMO_FIXTURE"] = "1"
                    environment["CURFEW_DEMO_SCENARIO"] = "background-enforcement"
                }
            #endif
            return environment
        }
    #endif

    /// Scene composition: main window + menu bar + Settings pane.
    var body: some Scene {
        WindowGroup(id: MainWorkspaceSection.windowID) {
            MainWindowView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 660)
        }
        .defaultSize(width: 1080, height: 720)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(Self.backgroundLaunch ? .suppressed : .presented)
        .restorationBehavior(Self.backgroundLaunch ? .disabled : .automatic)
        .commands {
            MainWorkspaceCommands(delegate: appDelegate)
            if CurfewUpdater.isAvailable {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheckForUpdates)
                }
            }
        }

        MenuBarExtra("Curfew", systemImage: model.menuBarSymbolName) {
            ContentView()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
                .frame(minWidth: 760, minHeight: 520)
        }
        .restorationBehavior(Self.backgroundLaunch ? .disabled : .automatic)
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
    var openMainWindow: (() -> Void)?
    var backgroundLaunch = CurfewLaunchBehavior.isBackgroundLaunch(
        arguments: ProcessInfo.processInfo.arguments
    )
    var activationProbe: () -> Bool = { NSApplication.shared.isActive }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldOpenUntitledFile(_: NSApplication) -> Bool {
        !backgroundLaunch
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if !backgroundLaunch || activationProbe() {
            openMainWindow?()
        } else {
            // Foreground opens activate after this callback; launchd recovery stays inactive.
            DispatchQueue.main.async { [weak self] in
                guard let self, activationProbe() else { return }
                openMainWindow?()
            }
        }
        return false
    }

    /// AppKit calls this whenever Curfew becomes the active app — including the
    /// user clicking back into a Curfew window after being away. Re-assert
    /// enforcement so a lockout that degraded while we were in the background
    /// recovers. No-ops when not locked.
    func applicationDidBecomeActive(_ notification: Notification) {
        model?.backgroundServiceManager.refreshStatus()
        model?.reassertEnforcementIfNeeded()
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

private struct MainWorkspaceCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

    var body: some Commands {
        delegate.openMainWindow = { openWindow(id: MainWorkspaceSection.windowID) }
        return CommandGroup(after: .windowArrangement) {
            Button("Open Curfew") { openWindow(id: MainWorkspaceSection.windowID) }
        }
    }
}
