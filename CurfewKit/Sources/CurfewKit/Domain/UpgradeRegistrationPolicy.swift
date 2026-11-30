import Foundation

/// Decides when the app must register a helper again after an upgrade.
///
/// Helpers restart themselves. This covers the ones that cannot: those shipped
/// before they watched their own file, and those launchd can no longer start.
public nonisolated enum UpgradeRegistrationPolicy {
    /// Longer than a helper needs to notice its replacement and be restarted.
    public static let supervisorGrace: TimeInterval = 90
    public static let daemonGrace: TimeInterval = 120

    /// A supervisor that still checks in is never removed during a lockout. One
    /// that stopped has no recovery left to lose.
    public static func shouldReregisterSupervisor(
        observedFor: TimeInterval,
        record: SupervisorHealthRecord?,
        appVersion: String,
        attemptedVersion: String?,
        lockoutActive: Bool,
        now: Date
    ) -> Bool {
        guard observedFor >= supervisorGrace, attemptedVersion != appVersion else { return false }
        guard let record, record.isFresh(at: now) else { return true }
        return !lockoutActive && record.bundleVersion != appVersion
    }

    public static func shouldReregisterDaemon(
        unreachableFor: TimeInterval,
        appVersion: String,
        attemptedVersion: String?,
        lockoutActive: Bool
    ) -> Bool {
        unreachableFor >= daemonGrace && attemptedVersion != appVersion && !lockoutActive
    }
}
