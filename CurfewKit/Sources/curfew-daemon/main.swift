import AppKit
import CurfewKit
import Foundation
import OSLog

/// How long the daemon waits without seeing an app heartbeat before
/// concluding the Curfew app has been force-killed and triggering its
/// shutdown enforcement. Generous enough to absorb a LaunchAgent respawn
/// (which usually completes in a few seconds) and a fresh tick loop
/// arming itself.
private let appHeartbeatTimeout: TimeInterval = 90

/// Seconds between daemon loop iterations. 15 keeps the daemon responsive
/// to bypass attempts without burning measurable CPU; combined with
/// `appHeartbeatTimeout`, the worst-case bypass detection window is
/// roughly 90–105 seconds.
private let loopInterval: TimeInterval = 15

/// Where the privileged daemon writes its own heartbeat so the app (and
/// integration tests) can verify the daemon is alive without parsing
/// `launchctl print` output.
private let daemonHeartbeatURL = SharedPaths.privilegedApplicationSupport
    .appendingPathComponent(".daemon-alive")

private let fileManager = FileManager.default

private let remoteCommandJWKSURL = CurfewServiceEndpoints.current.remoteCommandJWKS

private let remoteCommandStateStore = DaemonRemoteCommandStateStore(
    stateURL: SharedPaths.remoteCommandState
)

/// The shared record is user-writable, so require a recognized bundle identity
/// and a live process with that bundle before yielding to it.
private func liveEnforcementOwner() -> EnforcementOwner? {
    guard let owner = EnforcementOwnerStore.load(from: SharedPaths.enforcementOwnerLock),
          owner.hasRecognizedIdentity,
          let app = NSRunningApplication(processIdentifier: owner.processIdentifier),
          app.bundleIdentifier == owner.bundleIdentifier
    else { return nil }
    return owner
}

private func developmentMayApplyCommand() -> Bool {
    let owner = liveEnforcementOwner()
    return !DevelopmentDaemonSafety.shouldStandDown(
        flavor: .current,
        owner: owner,
        ownerIsLive: owner != nil
    )
}

/// Daemon composition root. Local MCP and remote MCP supply the same narrow
/// dependency, so enforcement policy does not know which transport produced a
/// deadline and a failure in either backend cannot suppress the other.
private let localBackend = DaemonLocalCommandBackend(
    userStore: LockoutDeadlineStore(recordURL: SharedPaths.lockoutDeadline),
    shadowStore: LockoutDeadlineStore(recordURL: SharedPaths.lockoutDeadlineShadow)
)
private let remoteBackend = DaemonRemoteMCPBackend(
    commandProcessor: DaemonRemoteCommandBackend(
        enrollmentStore: RemoteCommandEnrollmentStore(
            recordURL: SharedPaths.remoteCommandEnrollment
        ),
        inboxStore: RemoteCommandInboxStore(
            directoryURL: SharedPaths.remoteCommandInbox
        ),
        stateStore: remoteCommandStateStore,
        jwksProvider: HTTPRemoteCommandJWKSProvider(endpoint: remoteCommandJWKSURL),
        enforcementAllowed: { developmentMayApplyCommand() }
    ),
    stateStore: remoteCommandStateStore,
    resultExchange: RemoteCommandResultExchangeStore(
        resultsURL: SharedPaths.remoteCommandResults,
        acknowledgementsDirectoryURL: SharedPaths.remoteCommandResultAcknowledgements,
        requiredDirectoryOwnerUserID: 0
    )
)
// Remote discovery runs on its own queue. Local shadow mirroring must remain
// on the serialized status path rather than race that queue's file writes.
private let discoveryBackends = DaemonCommandBackendSet(backends: [remoteBackend])
private let commandBackends = DaemonCommandBackendSet(backends: [localBackend, remoteBackend])

/// Returns the age (in seconds) of the app-heartbeat file. Missing file
/// returns `.infinity` so the daemon treats it as a hard staleness.
private func appHeartbeatAge(now: Date) -> TimeInterval {
    legacyHeartbeatClock.age(heartbeatURL: SharedPaths.appHeartbeat, at: now)
}

/// Writes the daemon's own heartbeat file so external watchers can tell
/// whether the daemon is itself alive.
private func touchDaemonHeartbeat(now: Date) {
    do {
        try fileManager.createDirectory(
            at: daemonHeartbeatURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let payload = ISO8601DateFormatter().string(from: now)
            .data(using: .utf8) ?? Data()
        try payload.write(to: daemonHeartbeatURL, options: .atomic)
    } catch {
        daemonLogger.error(
            "daemon heartbeat write failed: \(error.localizedDescription, privacy: .public)"
        )
    }
}

/// Read before anything slow, while the path still names the running file.
private var handoffMonitor = BundleHandoffMonitor.current(executableIdentifier: "curfew-daemon")

daemonLogger.info("curfew-daemon launched")
if handoffMonitor == nil {
    daemonLogger.error("upgrade handoff unavailable; a replaced app needs a restart of this Mac")
}

// The daemon writes its own audit stream at /Library/Logs/Curfew/. Separate
// file, separate hash chain: this process runs as root while the app runs as
// the user, and giving them one file would mean either a lock protocol across
// a privilege boundary or interleaved lines. Root ownership of this file is
// also what makes its chain worth having — the person being audited cannot
// rewrite it without escalating first. See `Documentation/audit-log.md`.
AuditLog.bootstrap(stream: .daemon)
AuditLog.shared.emit(
    .daemonStarted,
    actor: .daemon,
    detail: [
        "pid": .int(Int(ProcessInfo.processInfo.processIdentifier)),
        "uid": .int(Int(getuid())),
        "loopIntervalSeconds": .int(Int(loopInterval)),
        "heartbeatTimeoutSeconds": .int(Int(appHeartbeatTimeout))
    ]
)

// File paths are resolved per tick so a daemon launched before login follows
// the console user after login. The live machine observer remains enabled.
private let protectionObserver = DaemonProtectionObserver()
private let effects: any DaemonEnforcementEffects = CurfewFlavor.current == .development
    ? DevelopmentDaemonEffects(underlying: SystemDaemonEffects())
    : SystemDaemonEffects()
private let observer = DaemonAuditObserver(auditLog: .shared)
var runtime = DaemonEnforcementRuntime(auditLog: .shared)
private var legacyHeartbeatClock = LegacyDaemonHeartbeatClock()

private func discoverRemoteCommands() {
    let backendSnapshot = discoveryBackends.synchronize(at: Date())
    for receipt in backendSnapshot.receipts {
        let stage = receipt.result.stage.rawValue
        daemonLogger.notice(
            "remote command \(receipt.result.commandID, privacy: .public) resolved as \(stage, privacy: .public)"
        )
    }
    for failure in backendSnapshot.failures {
        daemonLogger.error(
            "\(failure.backend, privacy: .public) backend failed: \(failure.message, privacy: .public)"
        )
    }
}

private func externalDeadline(
    control: AuthenticatedDaemonControl,
    now: Date
) -> LockoutDeadlineRecord? {
    _ = try? localBackend.synchronize(at: now)
    return commandBackends.activeDeadline(at: now) { candidate in
        control.activeLocalCandidate(candidate, now: now)
    }.deadline
}

private func logEnforcementEvent(
    _ event: DaemonEnforcementRuntime.LogEvent,
    breakGlassID: UUID?,
    workSummary: String
) {
    switch event {
    case .exiting:
        daemonLogger.info("no lockout left to enforce; daemon exiting")
    case .standingDown:
        let id = breakGlassID?.uuidString ?? "unknown"
        daemonLogger.notice("break-glass release \(id, privacy: .public) honored; standing down")
    case .holding(let until):
        // Name what is holding. "Protected work is live" alone sent whoever
        // was debugging this at 02:00 looking for a claim file that, for an
        // undeclared agent run, was never going to be there.
        let because = workSummary.isEmpty ? "declared claim" : workSummary
        daemonLogger.notice(
            """
            shutdown due but protected work is live (\(because, privacy: .public)); \
            holding until \(until, privacy: .public)
            """
        )
    case .issuedShutdown:
        daemonLogger.notice("app heartbeat stale during lockout; issued shutdown")
    case .shutdownFailed(let message):
        daemonLogger.error("shutdown dispatch failed; will retry: \(message, privacy: .public)")
    case .cancellationFailed(let message):
        daemonLogger
            .error("pending shutdown cancellation failed; will retry: \(message, privacy: .public)")
    case .idle:
        break
    }
}

private var workBlockGuard = WorkBlockGuard()

/// Brings Curfew back when it stops heartbeating mid-block. The daemon is root
/// and Curfew is a GUI app, so it launches it in the console user's session.
private func guardWorkBlock(now: Date) {
    let store = WorkBlockStore()
    let decision = workBlockGuard.decide(
        blockRunning: store.hasRunningBlock(at: now),
        heartbeatAge: WorkBlockHeartbeat(directory: store.directory).age(at: now),
        at: now
    )
    guard decision == .relaunchApp else { return }
    var console = stat()
    guard stat("/dev/console", &console) == 0, console.st_uid != 0 else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = [
        "asuser", "\(console.st_uid)", "/usr/bin/open", "-g",
        "-b", CurfewFlavor.current.bundleIdentifier, "--args", "--background"
    ]
    do {
        try process.run()
        daemonLogger.notice("Curfew stopped during a work block; relaunching it")
    } catch {
        daemonLogger
            .error("work block relaunch failed: \(error.localizedDescription, privacy: .public)")
    }
}

/// Whether the app is silent and an update replaced it. The signature is only
/// read during a silence, because reading it takes the whole bundle.
private func updateExplainsSilence(heartbeatAge: TimeInterval) -> Bool {
    heartbeatAge > appHeartbeatTimeout && handoffMonitor?.isReplacedByTrustedCopy() == true
}

private func userDeadlineExists() -> Bool {
    fileManager.fileExists(atPath: SharedPaths.lockoutDeadline.path)
}

private func evaluatePolicy(
    status: PrivilegedDaemonStatus, now: Date, requiresAuthenticatedHeartbeat: Bool,
    authenticatedHeartbeatAge: TimeInterval
) -> Bool {
    touchDaemonHeartbeat(now: now)
    guardWorkBlock(now: now)
    let record = status.activeRecord
    let heartbeatAge = requiresAuthenticatedHeartbeat
        ? authenticatedHeartbeatAge
        : appHeartbeatAge(now: now)
    // Read the mirror once: the same policy has to decide both which processes
    // count as live work and how long the resulting hold may last.
    let protectedWorkPolicy = ProtectedWorkPolicy.loadMirror()
    let protection = protectionObserver.observe(
        now: now,
        deadline: record,
        policy: protectedWorkPolicy
    )
    let breakGlass = protection.breakGlass
    let hasProtectedWork = protection.hasProtectedWork

    // The loop records what it *read*; `DaemonEnforcementRuntime` records what
    // was *done* about it. Keeping the two apart means no fact is written by a
    // layer that had to guess it.
    observer.record(
        DaemonAuditObserver.Observation(
            now: now,
            deadline: record,
            deadlineCameFromUserFile: userDeadlineExists(),
            heartbeatAge: heartbeatAge,
            heartbeatTimeout: appHeartbeatTimeout,
            appWasReplaced: updateExplainsSilence(heartbeatAge: heartbeatAge),
            hasActiveProtectedWork: hasProtectedWork,
            breakGlass: breakGlass
        )
    )

    let owner = liveEnforcementOwner()
    let outcome = DevelopmentDaemonSafety.evaluate(
        DaemonEnforcementDecision.Input(
            now: now,
            deadline: record,
            breakGlassActive: breakGlass != nil,
            heartbeatAge: heartbeatAge,
            heartbeatTimeout: appHeartbeatTimeout,
            hasActiveProtectedWork: hasProtectedWork,
            maximumDeferral: protectedWorkPolicy.maximumDeferral,
            persistedDeferralStart: DaemonDeferralMarker.load(),
            shutdownAlreadyIssued: runtime.shutdownIssued
        ),
        flavor: .current,
        owner: owner,
        ownerIsLive: owner != nil
    )

    let event = runtime.apply(outcome, effects: effects, now: now)
    logEnforcementEvent(event, breakGlassID: breakGlass?.id, workSummary: protection.liveSummary)

    // The authenticated listener stays alive for subsequent windows. All
    // cancellation and shadow cleanup has already passed through the policy.
    if runtime.shouldExit {
        runtime = DaemonEnforcementRuntime(auditLog: .shared)
    }
    return runtime.shutdownIssued
}

// This root-owned journal is separate from user-writable restriction state.
// Failure disables optional wake scheduling without interrupting enforcement.
private let sunriseOwner = CurfewFlavor.current.daemonLabel + ".sunrise"
private let sunrisePower = SunrisePowerIO(
    owner: sunriseOwner,
    functions: SunrisePowerIO.liveFunctions
)
private let sunriseScheduler: SunriseWakeScheduler? = {
    do {
        return try SunriseDaemonComposition.prepare(owner: sunriseOwner, power: sunrisePower)
    } catch {
        daemonLogger
            .error("Sunrise journal unavailable: \(error.localizedDescription, privacy: .public)")
        return nil
    }
}()

let service = AuthenticatedDaemonService(
    readExternal: externalDeadline,
    evaluate: evaluatePolicy,
    discover: discoverRemoteCommands,
    sunriseScheduler: sunriseScheduler,
    sunriseOwner: sunriseOwner,
    sunriseOnExternalPower: sunrisePower.onExternalPower,
    shouldHandOff: { handoffMonitor?.shouldHandOff(lockoutActive: $0) ?? false },
    handOff: {
        // launchd starts the replacement within its 15-second StartInterval,
        // or sooner when the app next connects to the Mach service.
        daemonLogger.notice("app bundle replaced; exiting so launchd starts the new daemon")
        exit(0)
    }
)
let listener = NSXPCListener(machServiceName: CurfewFlavor.current.daemonLabel)
listener.delegate = service
listener.resume()
service.start()
RunLoop.current.run()
