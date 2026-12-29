import AppKit
import CurfewKit
import Foundation
import OSLog

private let logger = Logger(subsystem: "studio.hypertext.curfew", category: "supervisor")

@MainActor
private final class Supervisor {
    private let appURL: URL
    private let bundleIdentifier: String
    private var policy = AppSupervisorPolicy()
    private var activeLaunch: UUID?
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    private let healthStore = SupervisorHealthStore.production()
    private var launchFailure: String?
    private var handoffMonitor: BundleHandoffMonitor?

    init(appURL: URL, bundleIdentifier: String, handoffMonitor: BundleHandoffMonitor?) {
        self.appURL = appURL
        self.bundleIdentifier = bundleIdentifier
        self.handoffMonitor = handoffMonitor
    }

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                guard app.bundleIdentifier == self?.bundleIdentifier else { return }
                self?.reconcile()
            }
        }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcile()
                self?.handOffIfReplaced()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        reconcile()
    }

    /// A running work block counts like a lockout: killing Curfew mid-block
    /// must not buy minutes of back-off before it returns.
    private var lockoutActive: Bool {
        let now = Date()
        return LockoutDeadlineStore().load().map { now < $0.scheduledUnlockAt } ?? false
            || WorkBlockStore().hasRunningBlock(at: now)
    }

    /// Called from the timer only: a termination notice arriving between two
    /// ticks must not count as the second look at a file still being copied.
    private func handOffIfReplaced() {
        guard activeLaunch == nil,
              handoffMonitor?.shouldHandOff(lockoutActive: lockoutActive) == true
        else { return }
        logger.notice("App bundle replaced; exiting so launchd starts the new supervisor")
        exit(0)
    }

    private func reconcile() {
        let isRunning = NSRunningApplication.runningApplications(
            withBundleIdentifier: bundleIdentifier
        ).contains { !$0.isTerminated }
        if isRunning {
            launchFailure = nil
        }
        recordHealth()
        let now = Date()
        guard policy.shouldLaunch(at: now, appIsRunning: isRunning, lockoutActive: lockoutActive)
        else { return }
        let launch = UUID()
        activeLaunch = launch
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        configuration.arguments = ["--background"]
        #if CURFEW_STAGING
            if Bundle(url: appURL)?
                .object(forInfoDictionaryKey: "CurfewAcceptanceFixture") as? Bool == true {
                configuration.arguments.append("--supervisor-acceptance")
                if let path = Bundle(url: appURL)?.object(
                    forInfoDictionaryKey: "CurfewAcceptanceReportPath"
                ) as? String {
                    configuration.environment["CURFEW_ACCEPTANCE_REPORT"] = path
                }
            }
        #endif
        NSWorkspace.shared
            .openApplication(at: appURL, configuration: configuration) { [weak self] _, error in
                Task { @MainActor [weak self] in
                    self?.completeLaunch(launch, error: error)
                }
            }
        // A lost workspace callback must not leave recovery permanently blocked.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.completeLaunch(launch, error: CocoaError(.executableLoad))
        }
    }

    private func recordHealth() {
        do {
            try healthStore.save(SupervisorHealthRecord(
                lastCheckedAt: Date(), launchFailure: launchFailure,
                bundleVersion: handoffMonitor?.launchedVersion
                    ?? BundleVersion.read(application: appURL)
            ))
        } catch {
            logger
                .error(
                    "Supervisor health write failed: \(error.localizedDescription, privacy: .public)"
                )
        }
    }

    private func completeLaunch(_ launch: UUID, error: Error?) {
        guard activeLaunch == launch else { return }
        activeLaunch = nil
        policy.launchCompleted(at: Date())
        launchFailure = error?.localizedDescription
        recordHealth()
        if let error {
            logger.error("Curfew launch failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// Read before anything slow, while the path still names the running file.
let handoffMonitor = BundleHandoffMonitor.current(executableIdentifier: "curfew-supervisor")
let expectedIdentifier = CurfewFlavor.current.bundleIdentifier
guard let executableURL = SupervisorBundleLocation.executableURL(),
      let appURL = SupervisorBundleLocation.enclosingApplication(executableURL: executableURL),
      Bundle(url: appURL)?.bundleIdentifier == expectedIdentifier else {
    logger.error("Supervisor is outside its matching Curfew bundle")
    exit(78)
}

private let supervisor = MainActor.assumeIsolated {
    let supervisor = Supervisor(
        appURL: appURL, bundleIdentifier: expectedIdentifier, handoffMonitor: handoffMonitor
    )
    supervisor.start()
    return supervisor
}

RunLoop.main.run()
