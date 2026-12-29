import Darwin
import Foundation

/// Last enforcement state settled by the running app, not a schedule forecast.
/// Local readers must reject stale snapshots instead of claiming a live phase.
public struct CurfewObservedStatus: Codable, Equatable, Sendable {
    public struct Enforcement: Codable, Equatable, Sendable {
        public let phase: String
        public let warningStage: String
        public let remainingSeconds: Int?
        public let canRequestExtension: Bool
        public let lockDate: Date?
        public let unlockDate: Date?
        public let overrideEndsAt: Date?
        public let trigger: String?
        public let mode: String?
        public let unavailableReason: String?
    }

    public struct Health: Codable, Equatable, Sendable {
        public let status: String
        public let code: String?
    }

    public let observedAt: Date
    public let writerPID: Int32
    public let enforcement: Enforcement
    public let health: Health
    public let activeGate: String?

    public var phase: String { enforcement.phase }
    public var warningStage: String { enforcement.warningStage }
    public var remainingSeconds: Int? { enforcement.remainingSeconds }
    public var minutesRemaining: Int? { enforcement.remainingSeconds.map { $0 / 60 } }
    public var canRequestExtension: Bool { enforcement.canRequestExtension }
    public var lockDate: Date? { enforcement.lockDate }
    public var unlockDate: Date? { enforcement.unlockDate }
    public var overrideEndsAt: Date? { enforcement.overrideEndsAt }
    public var trigger: String? { enforcement.trigger }
    public var mode: String? { enforcement.mode }
    public var unavailableReason: String? { enforcement.unavailableReason }

    public var availabilityDescription: String {
        switch unavailableReason {
        case "curfew_off":
            String(
                localized: "Curfew is off.",
                bundle: .module,
                comment: "Observed status explanation when enforcement is disabled."
            )
        case "another_curfew_enforces":
            String(
                localized: "Another Curfew app is enforcing; this build is standing by.",
                bundle: .module,
                comment: "Observed status explanation when another Curfew instance owns enforcement."
            )
        case "enforcement_degraded":
            String(
                localized: "Curfew protection is degraded. Check Curfew Settings before relying on a lockout.",
                bundle: .module,
                comment: "Observed status explanation when enforcement health is degraded."
            )
        default:
            String(
                localized: "Curfew has not reported active enforcement recently.",
                bundle: .module,
                comment: "Observed status explanation when status is stale or missing."
            )
        }
    }

    public init(
        evaluation: CurfewEvaluation,
        observedAt: Date,
        enforcementRunning: Bool,
        ownsLockout: Bool,
        protectionHealthy: Bool = true,
        healthCode: String? = nil,
        maintenancePaused: Bool = false,
        overrideEndsAt: Date? = nil,
        activeGate: String? = nil,
        mode: CurfewMode = .time,
        writerPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        self.observedAt = observedAt
        self.writerPID = writerPID
        self.health = Self.resolveHealth(
            protectionHealthy: protectionHealthy,
            healthCode: healthCode,
            maintenancePaused: maintenancePaused
        )
        self.activeGate = activeGate
        let unavailableReason = Self.resolveUnavailableReason(
            evaluation: evaluation,
            enforcementRunning: enforcementRunning,
            ownsLockout: ownsLockout,
            protectionHealthy: protectionHealthy
        )
        self.enforcement = Self.resolveEnforcement(
            evaluation: evaluation,
            unavailableReason: unavailableReason,
            overrideEndsAt: overrideEndsAt,
            mode: mode
        )
    }

    private static func resolveHealth(
        protectionHealthy: Bool,
        healthCode: String?,
        maintenancePaused: Bool
    ) -> Health {
        if maintenancePaused {
            return Health(status: "paused", code: "maintenance_paused")
        }
        if !protectionHealthy {
            return Health(status: "degraded", code: healthCode ?? "enforcement_degraded")
        }
        return Health(status: "healthy", code: nil)
    }

    private static func resolveUnavailableReason(
        evaluation: CurfewEvaluation,
        enforcementRunning: Bool,
        ownsLockout: Bool,
        protectionHealthy: Bool
    ) -> String? {
        guard !enforcementRunning || (evaluation.phase == .locked && !ownsLockout) ||
            !protectionHealthy
        else { return nil }
        if !enforcementRunning { return "curfew_off" }
        if !protectionHealthy { return "enforcement_degraded" }
        return "another_curfew_enforces"
    }

    private static func resolveEnforcement(
        evaluation: CurfewEvaluation,
        unavailableReason: String?,
        overrideEndsAt: Date?,
        mode: CurfewMode
    ) -> Enforcement {
        if let unavailableReason {
            return Enforcement(
                phase: "unknown", warningStage: "none", remainingSeconds: nil,
                canRequestExtension: false, lockDate: nil, unlockDate: nil,
                overrideEndsAt: nil, trigger: nil, mode: nil, unavailableReason: unavailableReason
            )
        }
        let remainingSeconds: Int? = if evaluation.phase == .dayOff {
            nil
        } else {
            evaluation.minutesRemaining.multipliedReportingOverflow(by: 60).overflow
                ? nil
                : evaluation.minutesRemaining * 60
        }
        return Enforcement(
            phase: phaseName(evaluation.phase),
            warningStage: warningStageName(evaluation.warningStage),
            remainingSeconds: remainingSeconds,
            canRequestExtension: evaluation.canRequestExtension,
            lockDate: evaluation.lockDate,
            unlockDate: evaluation.unlockDate,
            overrideEndsAt: overrideEndsAt,
            trigger: evaluation.trigger.rawValue,
            mode: mode.rawValue,
            unavailableReason: nil
        )
    }

    private static func warningStageName(_ stage: WarningStage) -> String {
        switch stage {
        case .none: "none"
        case .thirtyMinutes: "T-30"
        case .fifteenMinutes: "T-15"
        case .fiveMinutes: "T-5"
        case .twoMinutes: "T-2"
        case .oneMinute: "T-1"
        case .lockout: "lockout"
        }
    }

    fileprivate func hasSameState(as other: Self) -> Bool {
        enforcement == other.enforcement &&
            health == other.health &&
            activeGate == other.activeGate
    }
}

/// Atomic, user-owned mirror for bundled CLI and local MCP read-only tools.
/// It is advisory: the root daemon remains the lockout authority.
public struct CurfewObservedStatusStore {
    public let fileURL: URL

    public init(fileURL: URL = SharedPaths.observedEnforcementStatus) {
        self.fileURL = fileURL
    }

    public func save(_ status: CurfewObservedStatus) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(status)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }

    public func loadFresh(
        at now: Date,
        maximumAge: TimeInterval = 60,
        isWriterAlive: (Int32) -> Bool = CurfewObservedStatusStore.processIsAlive
    ) -> CurfewObservedStatus? {
        guard let data = try? BoundedRegularFileReader.read(fileURL, maximumBytes: 4096)
        else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let status = try? decoder.decode(CurfewObservedStatus.self, from: data),
              status.writerPID > 0,
              isWriterAlive(status.writerPID),
              status.observedAt <= now,
              now.timeIntervalSince(status.observedAt) <= maximumAge
        else { return nil }
        return status
    }

    public static func processIsAlive(_ pid: Int32) -> Bool {
        pid > 0 && (Darwin.kill(pid, 0) == 0 || errno == EPERM)
    }

    /// Serialize the incumbent check and atomic replacement across app
    /// processes. A busy writer skips this tick instead of blocking the UI.
    public func withPublicationLock(_ body: () throws -> Void) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let descriptor = Darwin.open(
            fileURL.appendingPathExtension("lock").path,
            O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { Darwin.close(descriptor) }
        guard Darwin.lockf(descriptor, F_TLOCK, 0) == 0 else {
            if errno == EACCES || errno == EAGAIN {
                return
            }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { Darwin.lockf(descriptor, F_ULOCK, 0) }
        try body()
    }
}

/// Coalesces unchanged one-second app ticks while publishing state transitions
/// immediately and refreshing a stable observation before readers mark it stale.
public final class CurfewObservedStatusPublisher {
    private let store: CurfewObservedStatusStore
    private let refreshInterval: TimeInterval
    private let writerPID: Int32
    private let isWriterAlive: (Int32) -> Bool
    private var lastPublished: CurfewObservedStatus?

    public init(
        store: CurfewObservedStatusStore = CurfewObservedStatusStore(),
        refreshInterval: TimeInterval = 15,
        writerPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        isWriterAlive: @escaping (Int32) -> Bool = CurfewObservedStatusStore.processIsAlive
    ) {
        self.store = store
        self.refreshInterval = refreshInterval
        self.writerPID = writerPID
        self.isWriterAlive = isWriterAlive
    }

    public func publish(
        evaluation: CurfewEvaluation,
        observedAt: Date,
        enforcementRunning: Bool,
        ownsLockout: Bool,
        protectionHealthy: Bool = true,
        healthCode: String? = nil,
        maintenancePaused: Bool = false,
        overrideEndsAt: Date? = nil,
        activeGate: String? = nil,
        mode: CurfewMode = .time
    ) throws {
        let status = CurfewObservedStatus(
            evaluation: evaluation,
            observedAt: observedAt,
            enforcementRunning: enforcementRunning,
            ownsLockout: ownsLockout,
            protectionHealthy: protectionHealthy,
            healthCode: healthCode,
            maintenancePaused: maintenancePaused,
            overrideEndsAt: overrideEndsAt,
            activeGate: activeGate,
            mode: mode,
            writerPID: writerPID
        )
        if let lastPublished,
           status.hasSameState(as: lastPublished),
           observedAt >= lastPublished.observedAt,
           observedAt.timeIntervalSince(lastPublished.observedAt) < refreshInterval {
            return
        }
        try store.withPublicationLock {
            let incumbent = store.loadFresh(at: observedAt, isWriterAlive: isWriterAlive)
            if let lastPublished,
               status.hasSameState(as: lastPublished),
               incumbent?.writerPID == writerPID,
               observedAt >= lastPublished.observedAt,
               observedAt.timeIntervalSince(lastPublished.observedAt) < refreshInterval {
                return
            }
            if let incumbent, incumbent.writerPID != writerPID,
               Self.priority(of: incumbent) > Self.priority(of: status) ||
               Self.priority(of: incumbent) == Self.priority(of: status) &&
               incumbent.writerPID < writerPID {
                return
            }
            try store.save(status)
            lastPublished = status
        }
    }

    private static func priority(of status: CurfewObservedStatus) -> Int {
        switch status.phase {
        case "locked": 3
        case "unknown": 1
        default: 2
        }
    }
}
