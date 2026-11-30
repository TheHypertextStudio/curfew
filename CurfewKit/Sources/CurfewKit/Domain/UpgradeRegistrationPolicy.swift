import Foundation

/// Why the supervisor may need to be registered again.
public nonisolated enum SupervisorFault: Equatable, Sendable {
    /// Checking in from a different app version, or from before versions were stamped.
    case outdated
    /// Not checking in, as when launchd cannot start it.
    case silent

    public init?(record: SupervisorHealthRecord?, appVersion: String, now: Date) {
        guard let record, record.isFresh(at: now) else {
            self = .silent
            return
        }
        guard record.bundleVersion != appVersion else { return nil }
        self = .outdated
    }
}

/// Measures how long one fault has been seen without interruption.
///
/// Elapsed time alone proves nothing: after sleep or a clock change a healthy
/// helper looks as stale as a dead one until it has had a chance to answer.
public nonisolated struct ContinuousFault<Fault: Equatable & Sendable>: Sendable {
    /// The app observes every second. A longer silence between observations
    /// means the Mac was not watching.
    private static var maximumGap: TimeInterval {
        15
    }

    private var fault: Fault?
    private var since = Date.distantPast
    private var lastObservedAt = Date.distantPast

    public init() {}

    public mutating func observe(_ current: Fault?, at now: Date) -> TimeInterval {
        let gap = now.timeIntervalSince(lastObservedAt)
        if current == nil || current != fault || gap < 0 || gap > Self.maximumGap {
            since = now
        }
        fault = current
        lastObservedAt = now
        return now.timeIntervalSince(since)
    }
}

/// Decides when the app must register a helper again after an upgrade.
///
/// Helpers restart themselves. This covers the ones that cannot: those shipped
/// before they watched their own file, and those launchd can no longer start.
public nonisolated enum UpgradeRegistrationPolicy {
    /// Longer than a helper needs to notice its replacement and be restarted.
    public static let supervisorGrace: TimeInterval = 90
    public static let daemonGrace: TimeInterval = 120

    /// Nothing is removed during a lockout. A removal opens a gap, and the app
    /// that must register the replacement can be killed inside it.
    public static func shouldReregister(
        faultFor: TimeInterval,
        grace: TimeInterval,
        appVersion: String,
        attemptedVersion: String?,
        lockoutActive: Bool
    ) -> Bool {
        !lockoutActive && faultFor >= grace && attemptedVersion != appVersion
    }
}
