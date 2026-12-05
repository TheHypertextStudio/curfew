import Foundation

/// Decides when a running app whose bundle was replaced should quit so the
/// supervisor can open the new version.
///
/// The supervisor verifies the new bundle's signature before it restarts from
/// it. Its check-in from that version therefore shows that the bundle is
/// complete and that something is running that will open the app again.
public nonisolated struct ReplacedAppPolicy: Sendable {
    /// Long enough for an installer that relaunches the app itself to do so.
    public static let grace: TimeInterval = 60

    private var replacement = ContinuousFault<String>()

    public init() {}

    /// - Parameter mayQuit: No lockout, warning or window would be interrupted.
    public mutating func shouldQuit(
        runningVersion: String,
        installedVersion: String?,
        supervisor: SupervisorHealthRecord?,
        mayQuit: Bool,
        now: Date
    ) -> Bool {
        var ready: String?
        if let installedVersion, installedVersion != runningVersion,
           let supervisor, supervisor.isFresh(at: now),
           supervisor.launchFailure == nil, supervisor.bundleVersion == installedVersion {
            ready = installedVersion
        }
        let seenFor = replacement.observe(ready, at: now)
        return ready != nil && mayQuit && seenFor >= Self.grace
    }
}
