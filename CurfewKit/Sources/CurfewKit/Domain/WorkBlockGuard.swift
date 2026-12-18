import Foundation

/// Decides when the privileged daemon brings Curfew back during a work block.
///
/// Quitting or killing Curfew mid-block must not end the block, so while one
/// runs the daemon relaunches the app whenever the app's heartbeat goes stale.
/// Outside a block a missing app is the owner's choice and the guard leaves it.
public nonisolated struct WorkBlockGuard: Sendable {
    public enum Decision: Equatable, Sendable {
        case none
        case relaunchApp
    }

    /// The app touches its heartbeat every few seconds during a block, so this
    /// leaves room for a slow launch without letting a kill last long.
    public static let heartbeatTimeout: TimeInterval = 30
    /// The daemon ticks every 15 seconds; one request per tick is enough, and
    /// a launch that is still starting must not be asked for again at once.
    public static let relaunchSpacing: TimeInterval = 15

    private var lastRelaunchAt: Date?

    public init() {}

    public mutating func decide(
        blockRunning: Bool,
        heartbeatAge: TimeInterval,
        at now: Date
    ) -> Decision {
        guard blockRunning, heartbeatAge > Self.heartbeatTimeout else { return .none }
        if let lastRelaunchAt, now >= lastRelaunchAt,
           now.timeIntervalSince(lastRelaunchAt) < Self.relaunchSpacing {
            return .none
        }
        lastRelaunchAt = now
        return .relaunchApp
    }
}

/// The file the app touches while a work block runs, so the root daemon can
/// tell a running Curfew from a killed one without any lockout being armed.
public nonisolated struct WorkBlockHeartbeat: Sendable {
    public let url: URL

    public init(directory: URL = WorkBlockStore().directory) {
        self.url = directory.appendingPathComponent("app-heartbeat")
    }

    public func touch(at date: Date) {
        let manager = FileManager.default
        try? manager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        if !manager.fileExists(atPath: url.path) {
            manager.createFile(atPath: url.path, contents: Data())
        }
        try? manager.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    /// Seconds since the last touch. A missing file reads as infinitely stale,
    /// and a touch dated in the future (a clock moved back) reads as fresh.
    public func age(at date: Date) -> TimeInterval {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date else { return .infinity }
        return max(0, date.timeIntervalSince(modified))
    }
}

public extension WorkBlockStore {
    /// Whether any block runs now, read from disk so the daemon and the
    /// supervisor see the same state the app saved.
    func hasRunningBlock(at date: Date) -> Bool {
        loadEngine().policy(at: date) != nil
    }
}
