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
    private var candidate: ExecutableFileIdentity?
    private var observationsToSkip = 0

    public init(launched: ExecutableFileIdentity) {
        self.launched = launched
    }

    /// - Parameters:
    ///   - current: The file now at the launch path, or `nil` while it is absent.
    ///   - lockoutActive: Always keeps the running helper. launchd starts the
    ///     replacement seconds after the exit, and anyone who can write the
    ///     bundle could delete it in between, leaving nothing to enforce.
    ///   - verify: Returns whether the bundle on disk is acceptably signed.
    public mutating func shouldHandOff(
        current: ExecutableFileIdentity?,
        lockoutActive: Bool,
        verify: () -> Bool
    ) -> Bool {
        guard !lockoutActive, let current, current != launched, current == candidate else {
            candidate = lockoutActive || current == launched ? nil : current
            observationsToSkip = 0
            return false
        }
        if observationsToSkip > 0 {
            observationsToSkip -= 1
            return false
        }
        guard verify() else {
            observationsToSkip = Self.observationsSkippedAfterRefusal
            return false
        }
        return true
    }
}
