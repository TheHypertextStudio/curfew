import AppKit
import CurfewKit
import Foundation
import OSLog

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
    /// Whether the pending quit comes from logout, restart, or shutdown.
    lazy var systemSessionEndingProbe: () -> Bool = { [weak self] in
        self?.powerOffObserved == true || Self.quitEventEndsSession()
    }

    private var powerOffObserved = false
    private var powerOffObserver: NSObjectProtocol?
    private var headlessAdoptionInFlight = false

    func applicationDidFinishLaunching(_: Notification) {
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.powerOffObserved = true
        }
        // `curfew --ssh-enroll` runs as a separate process. Its notification
        // carries nothing; the Keychain marker is the only authority.
        headlessEnrollmentObserver = DistributedNotificationCenter.default().addObserver(
            forName: .headlessAccountEnrollmentReady, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.adoptHeadlessEnrollmentIfReady() }
        }
    }

    /// Adopts an enrollment that `curfew --ssh-enroll` finished while this app
    /// was running, then consumes its marker.
    private func adoptHeadlessEnrollmentIfReady() {
        guard let model else { return }
        if RuntimeEnvironment.isUnitTestHost {
            applyHeadlessEnrollment(for: model)
            return
        }
        guard !headlessAdoptionInFlight else { return }
        headlessAdoptionInFlight = true
        let store = secretStore
        let current = model.settings.accountSync.enrollment
        Task.detached(priority: .utility) { [weak self] in
            let pending = AccountEnrollmentPendingStore(secretStore: store)
            let adopted: AccountDeviceEnrollment?
            do {
                adopted = try pending.pendingHeadlessAdoption(current: current)
            } catch {
                accountOAuthLogger.error(
                    "Could not adopt SSH enrollment: \(error.localizedDescription, privacy: .public)"
                )
                adopted = nil
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                headlessAdoptionInFlight = false
                guard let adopted, let model = self.model else { return }
                if model.settings.accountSync.enrollment != adopted {
                    model.settings.accountSync.enrollment = adopted
                }
                do {
                    try pending.clearHeadlessActivation(adopted)
                } catch {
                    accountOAuthLogger.error(
                        "Could not clear SSH enrollment marker: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
        }
    }

    private func applyHeadlessEnrollment(for model: CurfewAppModel) {
        let pending = AccountEnrollmentPendingStore(secretStore: secretStore)
        do {
            guard let enrollment = try pending.pendingHeadlessAdoption(
                current: model.settings.accountSync.enrollment
            ) else { return }
            model.settings.accountSync.enrollment = enrollment
            try pending.clearHeadlessActivation(enrollment)
        } catch {
            accountOAuthLogger.error(
                "Could not adopt SSH enrollment: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Quitting must not end an enforced lockout. Logout, restart, and shutdown
    /// still proceed, so the Mac is never held on.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !model.allowsQuit, !systemSessionEndingProbe() else {
            return .terminateNow
        }
        return .terminateCancel
    }

    private static func quitEventEndsSession() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEQuitApplication)
        else { return false }
        let keyword = AEKeyword(kAEQuitReason)
        let reason = event.attributeDescriptor(forKeyword: keyword)?.typeCodeValue
            ?? event.paramDescriptor(forKeyword: keyword)?.typeCodeValue
        let sessionEnding = [
            kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAERestart,
            kAEShowShutdownDialog, kAEShutDown
        ].map { OSType($0) }
        return reason.map { sessionEnding.contains($0) } ?? false
    }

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

    private let callbackRouter: any AccountOAuthCallbackRouting
    private let secretStore: any AccountSecretStoring
    private var headlessEnrollmentObserver: NSObjectProtocol?

    override convenience init() {
        self.init(
            callbackRouter: AccountOAuthCallbackRouter.shared,
            secretStore: KeychainAccountSecretStore()
        )
    }

    convenience init(callbackRouter: some AccountOAuthCallbackRouting) {
        self.init(callbackRouter: callbackRouter, secretStore: KeychainAccountSecretStore())
    }

    convenience init(callbackRouter: some AccountOAuthCallbackRouting & AccountSecretStoring) {
        self.init(callbackRouter: callbackRouter, secretStore: callbackRouter)
    }

    init(callbackRouter: any AccountOAuthCallbackRouting, secretStore: any AccountSecretStoring) {
        self.callbackRouter = callbackRouter
        self.secretStore = secretStore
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

    func application(_: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        model?.handleCloudKitRemoteNotification(userInfo)
    }

    /// AppKit calls this whenever Curfew becomes the active app — including the
    /// user clicking back into a Curfew window after being away. Re-assert
    /// enforcement so a lockout that degraded while we were in the background
    /// recovers. No-ops when not locked.
    func applicationDidBecomeActive(_ notification: Notification) {
        #if DEBUG
            // Visual captures retain synthetic health; background acceptance uses live recovery.
            if let model, model.isDemoSession, !model.isBackgroundAcceptanceSession {
                return
            }
        #endif
        adoptHeadlessEnrollmentIfReady()
        model?.backgroundServiceManager.refreshStatus()
        if let model, model.featureFlags.privilegedHelperEnabled {
            model.privilegedHelperManager.refreshStatus()
        }
        if let model, !model.isDemoSession, !model.privilegedHelperManager.maintenancePaused {
            // `reassertEnforcementIfNeeded()` already polls Accessibility and health.
            model.reassertEnforcementIfNeeded()
        } else {
            model?.reassertEnforcementIfNeeded()
            model?.refreshAccessibilityTrust()
        }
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
        model?.stopRestExperienceDisplay()
        model?.shutDownPresence()
        model?.recordAuditAppTerminating()
    }
}
