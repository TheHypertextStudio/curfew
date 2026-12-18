import AppKit
import CurfewKit
import OSLog

private let enforcerLogger = Logger(subsystem: "studio.hypertext.curfew", category: "work-blocks")

/// Keeps every app outside the running work block in the background.
///
/// It reacts to app activation and launch, and checks every two seconds as a
/// backstop for apps that come forward without posting either. All desktop
/// effects go through ``System`` so tests never touch real apps.
@MainActor
final class WorkBlockAppEnforcer {
    struct System {
        var frontmost: @MainActor () -> (bundleID: String, pid: pid_t)?
        /// Hides the app and answers whether it left the front.
        var hide: @MainActor (pid_t) -> Bool
        var activate: @MainActor (String) -> Void
        var terminate: @MainActor (pid_t) -> Void
        var showBlocked: @MainActor (String, WorkBlockBlockedKind) -> Void
        /// The latest focus report from each Chrome profile running the extension.
        var profileFocus: @MainActor () -> [BrowserProfileFocus]
        /// Minimizes the app's focused window and answers whether it worked.
        var minimizeFrontWindow: @MainActor (pid_t) -> Bool
    }

    private let system: System
    private let policy: @MainActor () -> WorkBlockAppPolicy
    private let auditLog: AuditLog?
    private var tracker = WorkBlockHideTracker()
    private var lastAllowedBundleID: String?
    private var lastAuditedBundleID: String?
    private var lastFrontBundleID: String?
    private var frontSince = Date.distantPast
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    init(
        system: System,
        policy: @escaping @MainActor () -> WorkBlockAppPolicy,
        auditLog: AuditLog? = nil
    ) {
        self.system = system
        self.policy = policy
        self.auditLog = auditLog
    }

    func start(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        guard observers.isEmpty else { return }
        for name in [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification
        ] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { [weak self] in self?.check(at: Date()) }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.check(at: Date()) }
        }
    }

    func stop(center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        observers.forEach(center.removeObserver)
        observers = []
        timer?.invalidate()
        timer = nil
    }

    func check(at date: Date) {
        guard let front = system.frontmost() else { return }
        if front.bundleID != lastFrontBundleID {
            lastFrontBundleID = front.bundleID
            frontSince = date
        }
        let policy = policy()
        let decision = policy.decision(for: front.bundleID)
        audit(front.bundleID, decision, at: date)
        guard decision == .block else {
            if WorkBlockBrowsers.isWorkBrowser(front.bundleID), policy.isEnforcing {
                checkChromeProfile(front, at: date)
                return
            }
            lastAllowedBundleID = front.bundleID
            tracker.reset(front.bundleID)
            return
        }
        if !system.hide(front.pid),
           tracker.recordFailedHide(front.bundleID, at: date),
           policy.mayTerminate(front.bundleID) {
            enforcerLogger.notice("Quit an app that would not hide during a work block.")
            system.terminate(front.pid)
            tracker.reset(front.bundleID)
        }
        if let lastAllowedBundleID {
            system.activate(lastAllowedBundleID)
        }
        let kind: WorkBlockBlockedKind = WorkBlockBrowsers
            .isOtherBrowser(front.bundleID) ? .otherBrowser : .app
        system.showBlocked(front.bundleID, kind)
    }

    /// Chrome stays usable in a profile running the extension. A window from
    /// any other profile is minimized, which leaves the work profile's windows
    /// where they are; hiding all of Chrome is the fallback.
    private func checkChromeProfile(_ front: (bundleID: String, pid: pid_t), at date: Date) {
        switch ChromeProfileCheck.state(
            reports: system.profileFocus(),
            chromeFrontSince: frontSince,
            now: date
        ) {
        case .extensionProfile:
            lastAllowedBundleID = front.bundleID
        case .pending:
            DispatchQueue.main
                .asyncAfter(deadline: .now() + ChromeProfileCheck.grace + 0.1) { [weak self] in
                    MainActor.assumeIsolated { self?.check(at: Date()) }
                }
        case .profileWithoutExtension:
            if !system.minimizeFrontWindow(front.pid) {
                _ = system.hide(front.pid)
            }
            // The next Chrome window to come forward starts its own grace.
            lastFrontBundleID = nil
            system.showBlocked(front.bundleID, .chromeProfile)
        }
    }

    /// One record per change of frontmost app, so the two-second backstop does
    /// not flood the log with the same decision.
    private func audit(_ bundleID: String, _ decision: WorkBlockAppPolicy.Decision, at date: Date) {
        guard decision == .block || bundleID != lastAuditedBundleID else { return }
        lastAuditedBundleID = bundleID
        guard policy().block != nil else { return }
        (auditLog ?? AuditLog.shared).emit(
            .workBlockAppDecided,
            actor: .app,
            detail: WorkBlockAppPolicy.auditDetail(bundleID: bundleID, decision: decision),
            at: date
        )
    }
}

/// Why an app was turned away, which decides what the notice offers.
enum WorkBlockBlockedKind: Equatable {
    /// An ordinary app, which a reason can allow until the block ends.
    case app
    /// Another browser; sites during a block go through Chrome.
    case otherBrowser
    /// A Chrome profile without the Curfew extension.
    case chromeProfile
}

extension WorkBlockAppEnforcer.System {
    static func live(
        showBlocked: @escaping @MainActor (String, WorkBlockBlockedKind) -> Void,
        profileFocus: @escaping @MainActor () -> [BrowserProfileFocus]
    ) -> Self {
        Self(
            frontmost: {
                guard let app = NSWorkspace.shared.frontmostApplication,
                      let id = app.bundleIdentifier else { return nil }
                return (id, app.processIdentifier)
            },
            hide: { pid in
                guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
                _ = app.hide()
                return NSWorkspace.shared.frontmostApplication?.processIdentifier != pid
            },
            activate: { bundleID in
                NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                    .first?.activate()
            },
            terminate: { pid in
                NSRunningApplication(processIdentifier: pid)?.forceTerminate()
            },
            showBlocked: showBlocked,
            profileFocus: profileFocus,
            minimizeFrontWindow: { pid in
                // Needs Accessibility, which Curfew already holds for its lock
                // screen; without it this fails and Chrome is hidden instead.
                let app = AXUIElementCreateApplication(pid)
                var window: CFTypeRef?
                guard AXUIElementCopyAttributeValue(
                    app,
                    kAXFocusedWindowAttribute as CFString,
                    &window
                )
                    == .success, let window else { return false }
                // swiftlint:disable:next force_cast
                let element = window as! AXUIElement
                return AXUIElementSetAttributeValue(
                    element,
                    kAXMinimizedAttribute as CFString,
                    kCFBooleanTrue
                )
                    == .success
            }
        )
    }
}
