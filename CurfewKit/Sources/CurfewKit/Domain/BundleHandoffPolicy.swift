import Foundation

/// Identifies one installed copy of a file. An installer that replaces the app
/// leaves the path alone and changes this.
public nonisolated struct ExecutableFileIdentity: Equatable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let size: Int64
    public let modifiedNanoseconds: Int64

    public init(device: UInt64, inode: UInt64, size: Int64, modifiedNanoseconds: Int64) {
        self.device = device
        self.inode = inode
        self.size = size
        self.modifiedNanoseconds = modifiedNanoseconds
    }

    public static func read(_ url: URL) -> Self? {
        var info = stat()
        guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return Self(
            device: UInt64(bitPattern: Int64(info.st_dev)),
            inode: UInt64(info.st_ino),
            size: Int64(info.st_size),
            modifiedNanoseconds: Int64(info.st_mtimespec.tv_sec) &* 1_000_000_000
                &+ Int64(info.st_mtimespec.tv_nsec)
        )
    }
}

/// An on-disk bundle whose signature has been verified.
public nonisolated struct ReplacementBundle: Equatable, Sendable {
    public let version: String

    public init(version: String) {
        self.version = version
    }
}

/// Decides when a running helper may exit so launchd restarts it from a replaced app.
///
/// Exiting is only safe when something trustworthy will start in its place.
/// Every other observation keeps the running process, which still holds its
/// enforcement state even though its file is gone.
public nonisolated struct BundleHandoffPolicy: Sendable {
    /// Verification hashes the whole bundle, so a refused one is not rechecked
    /// on every observation.
    private static let observationsSkippedAfterRefusal = 3

    private let launched: ExecutableFileIdentity
    private let launchedVersion: String
    private var candidate: ExecutableFileIdentity?
    private var observationsToSkip = 0

    public init(launched: ExecutableFileIdentity, launchedVersion: String) {
        self.launched = launched
        self.launchedVersion = launchedVersion
    }

    /// - Parameters:
    ///   - current: The file now at the launch path, or `nil` while it is absent.
    ///   - lockoutActive: Refuses an older build, which could reopen a fixed
    ///     bypass in the middle of the window it protects.
    ///   - verify: Returns the bundle only when its signature is acceptable.
    public mutating func shouldHandOff(
        current: ExecutableFileIdentity?,
        lockoutActive: Bool,
        verify: () -> ReplacementBundle?
    ) -> Bool {
        guard let current, current != launched, current == candidate else {
            candidate = current == launched ? nil : current
            observationsToSkip = 0
            return false
        }
        if observationsToSkip > 0 {
            observationsToSkip -= 1
            return false
        }
        guard let replacement = verify(),
              !lockoutActive || replacement.version
                  .compare(launchedVersion, options: .numeric) != .orderedAscending
        else {
            observationsToSkip = Self.observationsSkippedAfterRefusal
            return false
        }
        return true
    }
}
