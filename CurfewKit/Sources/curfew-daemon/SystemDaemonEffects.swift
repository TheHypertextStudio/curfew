import CurfewKit
import Foundation
import OSLog

/// Declared outside main.swift so it initializes lazily: the effects below can
/// log no matter where main.swift's top-level code has reached.
let daemonLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "privileged-daemon"
)

/// The persisted start of the current bounded deferral window.
///
/// The marker lives in the root-owned privileged directory rather than in
/// memory because a daemon that restarts must not get a fresh 30 minutes.
/// `launchd` will happily respawn this process, so an in-memory clock would
/// make the bound meaningless.
enum DaemonDeferralMarker {
    /// Reads when the current deferral window opened, if one is open.
    ///
    /// Whether a marker found here still *applies* is not decided here —
    /// `DaemonEnforcementDecision` drops one that predates the current lockout
    /// window or is dated in the future.
    static func load() -> Date? {
        let url = SharedPaths.enforcementDeferralMarker
        guard let data = try? BoundedRegularFileReader.read(url, maximumBytes: 4096),
              let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return ISO8601DateFormatter()
            .date(from: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func write(_ start: Date?) {
        let url = SharedPaths.enforcementDeferralMarker
        let fileManager = FileManager.default
        guard let start else {
            try? fileManager.removeItem(at: url)
            return
        }
        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let payload = ISO8601DateFormatter().string(from: start)
            try Data(payload.utf8).write(to: url, options: .atomic)
        } catch {
            daemonLogger.error(
                "deferral marker write failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}

/// The real machine. Every branch that used to be inline in the daemon loop
/// now lives behind `DaemonEnforcementEffects`, so `DaemonEnforcementRuntime`
/// can be driven by a recording spy in tests.
final class SystemDaemonEffects: DaemonEnforcementEffects {
    private let canceller: any PendingShutdownCanceling

    init(canceller: any PendingShutdownCanceling = SystemShutdownCanceller()) {
        self.canceller = canceller
    }

    func persistDeferralStart(_ start: Date?) {
        DaemonDeferralMarker.write(start)
    }

    func cancelPendingShutdown() throws {
        // `/sbin/shutdown -h +1` cannot be called off from user space, which
        // is exactly why the daemon has to do it on the user's behalf.
        try canceller.cancelPendingShutdown()
    }

    /// Invokes `/sbin/shutdown -h +1` as root. The `+1` gives any open
    /// applications one minute to save unsaved work and surfaces a system
    /// dialog the user cannot dismiss from user-space (the AppleScript
    /// path the app uses can be cancelled; this one cannot).
    ///
    /// Because it cannot be cancelled from user space, this is the command that
    /// makes `killall Curfew` a trap rather than an escape. The break-glass path
    /// in `curfew-ctl` is the documented way back out; see
    /// `Documentation/protected-work.md`.
    func issueShutdown() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/shutdown")
        process.arguments = ["-h", "+1", "Curfew enforcement: app process missing during lockout."]
        do {
            try process.run()
            daemonLogger.notice("/sbin/shutdown -h +1 issued by daemon")
        } catch {
            daemonLogger.error(
                "shutdown invocation failed: \(error.localizedDescription, privacy: .public)"
            )
            // Rethrown rather than recorded here, so `DaemonEnforcementRuntime`
            // writes one record describing what actually happened instead of an
            // `issued` line followed by a contradicting `failed` line.
            throw error
        }
    }

    /// Removes the shadow copy. Called after the deadline naturally elapses
    /// so the next launch starts clean.
    func clearDeadlineShadow() {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: SharedPaths.lockoutDeadlineShadow.path) else {
            return
        }
        try? fileManager.removeItem(at: SharedPaths.lockoutDeadlineShadow)
    }
}
