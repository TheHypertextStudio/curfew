import CurfewKit
import Foundation

nonisolated struct TaskBrowserIntegrationStatus: Equatable, Sendable {
    let detail: String
    let isHealthy: Bool
}

nonisolated struct TaskBrowserEnforcementViewModel: Equatable, Sendable {
    let docketAuthorization: TaskBrowserIntegrationStatus
    let docketPoll: TaskBrowserIntegrationStatus
    let extensionHeartbeat: TaskBrowserIntegrationStatus
    let nativeHost: TaskBrowserIntegrationStatus
    let enforcementReadiness: TaskBrowserIntegrationStatus
    let activeTaskTitle: String?
    let canToggleEnforcement: Bool
    /// Website limits stay on until a running work block ends, so turning
    /// them off cannot be a way out of the block.
    let isLockedByWorkBlock: Bool
    let workBlockRunning: Bool
    let enforcementEnabled: Bool
    let canBeginBreak: Bool
    let breakEndsAt: Date?

    init(
        settings: BrowserIntegrationSettings,
        isAuthorized: Bool,
        lastSuccessfulPoll: Date?,
        docketIsHealthy: Bool,
        nativeHealth: BrowserNativeHealth?,
        hostIsInstalled: Bool,
        installationError: String?,
        policy: BrowserPolicySnapshot?,
        canBeginBreak: Bool,
        workBlockRunning: Bool = false,
        now: Date
    ) {
        let pollIsFresh = docketIsHealthy && Self.isFresh(lastSuccessfulPoll, at: now)
        let extensionSeenAt: Date? = nativeHealth.flatMap { health -> Date? in
            guard !health.extensionOrigin.isEmpty, health.extensionSeenAt != .distantPast else {
                return nil
            }
            return health.extensionSeenAt
        }
        let extensionIsFresh = Self.isFresh(extensionSeenAt, at: now)
        let hostIsFresh = Self.isFresh(nativeHealth?.hostSeenAt, at: now)
        let hostIsHealthy = installationError == nil && hostIsInstalled && hostIsFresh
        // Docket is an optional trigger: Chrome is ready once the extension
        // and the native host answer, whether or not Docket is connected.
        let isReady = settings.setupIsComplete && extensionIsFresh && hostIsHealthy

        self.docketAuthorization = .init(
            detail: isAuthorized ? "Connected" : "Not connected",
            isHealthy: isAuthorized
        )
        self.docketPoll = .init(
            detail: lastSuccessfulPoll.map { Self.lastSeen($0, at: now) } ?? "Never",
            isHealthy: pollIsFresh
        )
        self.extensionHeartbeat = .init(
            detail: extensionSeenAt.map { Self.lastSeen($0, at: now) } ?? "Never",
            isHealthy: extensionIsFresh
        )
        if let installationError {
            self.nativeHost = .init(detail: installationError, isHealthy: false)
        } else if !hostIsInstalled {
            self.nativeHost = .init(detail: "Not installed", isHealthy: false)
        } else {
            self.nativeHost = .init(
                detail: hostIsFresh ? "Installed and responding" : "Installed but unavailable",
                isHealthy: hostIsFresh
            )
        }
        self.enforcementReadiness = .init(
            detail: isReady ? "Ready" : "Not ready",
            isHealthy: isReady
        )
        self.activeTaskTitle = policy?.task.title
        self.isLockedByWorkBlock = workBlockRunning && settings.enforcementEnabled
        self.workBlockRunning = workBlockRunning
        self.canToggleEnforcement = settings.setupIsComplete && !isLockedByWorkBlock
        self.enforcementEnabled = settings.enforcementEnabled
        self.canBeginBreak = canBeginBreak
        self.breakEndsAt = policy?.breakEndsAt.flatMap { $0 > now ? $0 : nil }
    }

    /// The Docket row's one status line: connected or not, then whether Docket
    /// answers and which task it reports.
    var connectionSummary: String {
        guard docketAuthorization.isHealthy else { return "Not connected" }
        guard docketPoll.isHealthy else { return "Connected · Docket isn't responding" }
        return "Connected · " + (activeTaskTitle ?? "No active task")
    }

    var connectionIsHealthy: Bool {
        !docketAuthorization.isHealthy || docketPoll.isHealthy
    }

    /// Preference, connection health, and active work are separate facts. Never
    /// describe a checked preference as proof that Chrome is currently limited.
    var statusSummary: String {
        if !enforcementEnabled {
            return canToggleEnforcement
                ? "Website limits are off."
                : "Add the Curfew Browser extension to Chrome to use website limits."
        }
        if !nativeHost.isHealthy {
            return "The Chrome connection needs attention. Check connection details below."
        }
        if !extensionHeartbeat.isHealthy {
            return "Open Chrome and check that the Curfew extension is enabled."
        }
        if breakEndsAt != nil {
            return "Website limits are paused for your break."
        }
        if workBlockRunning {
            return "Chrome is limited to this block's websites."
        }
        if docketAuthorization.isHealthy, !docketPoll.isHealthy {
            return "Docket isn't responding. Check your connection to Docket."
        }
        return "Chrome will be limited during your next work block."
    }

    private static func isFresh(_ date: Date?, at now: Date) -> Bool {
        guard let date else { return false }
        return date <= now.addingTimeInterval(5) && now.timeIntervalSince(date) <= 60
    }

    private static func lastSeen(_ date: Date, at now: Date) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 60 {
            return "Last seen just now"
        }
        let minutes = elapsed / 60
        return String(
            localized: "Last seen \(minutes) minute(s) ago",
            comment: "Relative elapsed minutes since last heartbeat."
        )
    }
}
