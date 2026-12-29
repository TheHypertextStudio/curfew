import Darwin
import Foundation
import OSLog

private let protectedWorkLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "protected-work"
)

/// Who filed a claim. Recorded so the lockout screen and the retrospective can
/// say *what* held enforcement off, and so a user who never wanted agents to
/// file claims can tell at a glance that one did.
public enum ProtectedWorkSource: String, Codable, Equatable, Sendable {
    /// The Curfew app itself.
    case app
    /// `curfew-ctl work claim`, typically from a shell script that wraps a
    /// long-running job.
    case cli
    /// The `curfew_declare_work` MCP tool.
    case mcp
}

/// One lease asserting that delegated work is in flight.
///
/// A claim is a heartbeat, not a reservation. It expires on its own and the
/// holder must re-assert to keep it alive, so an agent that crashes, is killed,
/// or simply finishes stops protecting anything within one lease. Nothing has
/// to notice the death and clean up.
public struct ProtectedWorkClaim: Codable, Equatable, Identifiable, Sendable {
    /// Stable key. Callers that renew pass the same id; callers that don't
    /// get a fresh one and their old claim simply expires.
    public let id: UUID

    /// Human-readable description of the work, e.g. `"delegate: build athena"`.
    public var label: String

    /// Which surface filed it.
    public var source: ProtectedWorkSource

    /// When the claim was first filed. Preserved across renewals so the
    /// activity log can show how long a job actually ran.
    public var startedAt: Date

    /// When the claim stops counting. Renewal moves this forward.
    public var expiresAt: Date

    public init(
        id: UUID = UUID(),
        label: String,
        source: ProtectedWorkSource,
        startedAt: Date,
        expiresAt: Date
    ) {
        self.id = id
        self.label = label
        self.source = source
        self.startedAt = startedAt
        self.expiresAt = expiresAt
    }

    /// Whether the claim still counts at `now`.
    public func isActive(at now: Date) -> Bool {
        now < expiresAt
    }
}

/// Atomic JSON store for ``ProtectedWorkClaim`` leases at
/// ``SharedPaths/protectedWorkClaims``.
///
/// Enforcement treats read failures as "no record" so an unreadable file
/// cannot hold enforcement off. Mutations and CLI inspection use throwing
/// reads so a corrupt file cannot be silently replaced or reported as empty.
/// Mutations hold a sidecar lock across the complete read and write so
/// concurrent callers cannot discard each other's claims. Readers see atomic
/// snapshots without waiting for a writer.
public struct ProtectedWorkStore {
    private static let maximumRecordBytes = 1_048_576

    private let fileManager: FileManager

    /// Where the claims live. Exposed for tests; production resolves it from
    /// ``SharedPaths``.
    public let recordURL: URL

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    public init(
        fileManager: FileManager = .default,
        recordURL: URL = SharedPaths.protectedWorkClaims
    ) {
        self.fileManager = fileManager
        self.recordURL = recordURL
    }

    // MARK: - Reads

    /// Every claim on disk, expired ones included.
    public func load() -> [ProtectedWorkClaim] {
        (try? loadThrowing()) ?? []
    }

    /// Reads claims for callers that must distinguish an absent file from
    /// unreadable or corrupt state before reporting success or mutating it.
    public func loadThrowing() throws -> [ProtectedWorkClaim] {
        guard let data = try BoundedRegularFileReader.read(
            recordURL,
            maximumBytes: Self.maximumRecordBytes
        ) else {
            return []
        }
        return try decoder.decode([ProtectedWorkClaim].self, from: data)
    }

    /// Claims that have not expired at `now`.
    public func activeClaims(now: Date) -> [ProtectedWorkClaim] {
        load().filter { $0.isActive(at: now) }
    }

    /// Whether anything is holding enforcement off at `now`.
    public func hasActiveWork(now: Date) -> Bool {
        !activeClaims(now: now).isEmpty
    }

    // MARK: - Writes

    /// Files a new claim or renews an existing one, and drops every expired
    /// claim in the same write so the file cannot grow without bound.
    ///
    /// - Parameters:
    ///   - id: pass an existing claim's id to renew it; omit to file a new one.
    ///   - label: human-readable description of the work.
    ///   - source: which surface is filing.
    ///   - leaseMinutes: requested lease, clamped by `policy`.
    ///   - now: current clock time.
    ///   - policy: supplies the lease clamp.
    /// - Returns: the stored claim, with its granted (possibly clamped) expiry.
    @discardableResult
    public func claim(
        id: UUID? = nil,
        label: String,
        source: ProtectedWorkSource,
        leaseMinutes: Int? = nil,
        now: Date,
        policy: ProtectedWorkPolicy
    ) throws -> ProtectedWorkClaim {
        try withExclusiveLock {
            let granted = policy.leaseMinutes(requested: leaseMinutes)
            let expiry = now.addingTimeInterval(TimeInterval(granted * 60))

            var claims = try loadThrowing().filter { $0.isActive(at: now) }
            var stored: ProtectedWorkClaim

            if let id, let index = claims.firstIndex(where: { $0.id == id }) {
                claims[index].label = label
                claims[index].source = source
                claims[index].expiresAt = expiry
                stored = claims[index]
            } else {
                stored = ProtectedWorkClaim(
                    id: id ?? UUID(),
                    label: label,
                    source: source,
                    startedAt: now,
                    expiresAt: expiry
                )
                claims.append(stored)
            }

            try save(claims)
            protectedWorkLogger.info(
                """
                protected-work claim \(stored.id.uuidString, privacy: .public) \
                held for \(granted, privacy: .public) min
                """
            )
            return stored
        }
    }

    /// Drops one claim. No-ops when the id is unknown.
    public func release(id: UUID) throws {
        try withExclusiveLock {
            let remaining = try loadThrowing().filter { $0.id != id }
            try save(remaining)
            protectedWorkLogger
                .info("protected-work claim \(id.uuidString, privacy: .public) released")
        }
    }

    /// Drops every claim. Called when a lockout window ends so the next one
    /// starts from nothing.
    public func clear() throws {
        try withExclusiveLock {
            guard fileManager.fileExists(atPath: recordURL.path) else { return }
            try fileManager.removeItem(at: recordURL)
        }
    }

    // MARK: - Private

    private func withExclusiveLock<T>(_ body: () throws -> T) throws -> T {
        let lockURL = recordURL.appendingPathExtension("lock")
        try fileManager.createDirectory(
            at: lockURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let descriptor = open(
            lockURL.path,
            O_CREAT | O_RDWR | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC,
            0o600
        )
        guard descriptor >= 0 else {
            if errno == ELOOP {
                throw ProtectedWorkLockError.unsafeEntry
            }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(descriptor) }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard metadata.st_mode & S_IFMT == S_IFREG, metadata.st_nlink == 1 else {
            throw ProtectedWorkLockError.unsafeEntry
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    private func save(_ claims: [ProtectedWorkClaim]) throws {
        let data = try encoder.encode(claims)
        guard data.count <= Self.maximumRecordBytes else {
            throw ProtectedWorkWriteError.recordTooLarge(maximumBytes: Self.maximumRecordBytes)
        }
        try fileManager.createDirectory(
            at: recordURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: recordURL, options: .atomic)
        // Claim labels quote whatever the agent was doing; on a shared machine
        // that should not be world-readable. `Data.write` lands at 0644, so
        // tighten after the atomic rename completes.
        try? fileManager.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o600))],
            ofItemAtPath: recordURL.path
        )
    }
}

/// Everything the enforcement paths read to decide whether destroying the
/// user's background work is safe right now.
///
/// Bundled so the app can hold one injectable value instead of three, which is
/// what lets a wiring test point the whole carve-out at a temporary directory
/// and assert that settings, live claims, live processes, and the emergency
/// release actually reach the shutdown workflow.
public struct ProtectedWorkStores {
    /// Declared protected-work leases.
    public var claims: ProtectedWorkStore

    /// The emergency release record.
    public var breakGlass: BreakGlassStore

    /// Undeclared work observed on the machine itself — a running agent CLI
    /// or someone logged in over the network.
    ///
    /// Defaults to ``LiveProtectedWorkMonitor/disabled`` rather than
    /// ``LiveProtectedWorkMonitor/system`` on purpose. A default that reads
    /// the real process table would make every test that builds a model
    /// depend on what happens to be running on the machine at the time —
    /// and the machine a Curfew developer runs the suite on is precisely the
    /// machine most likely to have a `claude` process on it. Production opts
    /// in explicitly through `CurfewAppModel.enableLiveProtectedWorkDetection()`.
    public var live: LiveProtectedWorkMonitor

    public init(
        claims: ProtectedWorkStore = ProtectedWorkStore(),
        breakGlass: BreakGlassStore = BreakGlassStore(),
        live: LiveProtectedWorkMonitor = .disabled
    ) {
        self.claims = claims
        self.breakGlass = breakGlass
        self.live = live
    }

    /// Whether anything — declared or observed — should hold a destructive
    /// action off at `now`.
    ///
    /// The single place the two sources are combined, so the app and the
    /// daemon cannot answer this differently.
    public func hasProtectedWork(now: Date, policy: ProtectedWorkPolicy) -> Bool {
        claims.hasActiveWork(now: now) || live.observe(policy: policy).isActive
    }
}

private enum ProtectedWorkLockError: LocalizedError {
    case unsafeEntry

    var errorDescription: String? {
        String(
            localized: "The protected-work lock must be a regular file with one link.",
            bundle: .module,
            comment: "Error when protected-work lock file is unsafe."
        )
    }
}

private enum ProtectedWorkWriteError: LocalizedError {
    case recordTooLarge(maximumBytes: Int)

    var errorDescription: String? {
        switch self {
        case .recordTooLarge(let maximumBytes):
            String(
                localized: """
                Protected-work claims exceed \(maximumBytes) encoded byte(s). \
                Shorten labels or release existing claims.
                """,
                bundle: .module,
                comment: "Error when encoded protected-work claims exceed maximum size."
            )
        }
    }
}
