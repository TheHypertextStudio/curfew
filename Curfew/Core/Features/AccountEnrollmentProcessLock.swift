import CurfewKit
import Darwin
import Foundation

final class AccountEnrollmentProcessLock {
    private let descriptor: Int32

    init(name: String, testOverride: String? = nil, testURL: URL? = nil) throws {
        let path = Self.lockURL(name: name, testOverride: testOverride, testURL: testURL)
        let directory = path.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw AccountOAuthEnrollmentError.invalidResponse }
        defer { close(parent) }
        var parentStat = stat()
        // Another user who can write this directory could replace the lock
        // file between open and flock, so two sign-ins would hold different locks.
        guard fstat(parent, &parentStat) == 0, parentStat.st_uid == geteuid(),
              (parentStat.st_mode & 0o022) == 0
        else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        let file = openat(
            parent, path.lastPathComponent, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600
        )
        guard file >= 0 else { throw AccountOAuthEnrollmentError.invalidResponse }
        var acquired = false
        defer {
            if !acquired {
                close(file)
            }
        }
        var info = stat()
        guard fstat(file, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid(), info.st_nlink == 1,
              (info.st_mode & 0o077) == 0
        else { throw AccountOAuthEnrollmentError.invalidResponse }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            throw AccountOAuthEnrollmentError.authenticationInProgress
        }
        self.descriptor = file
        acquired = true
    }

    deinit {
        close(descriptor)
    }

    private static func lockURL(name: String, testOverride: String?, testURL: URL?) -> URL {
        #if DEBUG
            if RuntimeEnvironment.hasLoadedTestRuntime {
                if let testURL {
                    return testURL
                }
                if let testOverride, let value = getenv(testOverride) {
                    return URL(fileURLWithPath: String(cString: value))
                }
                return FileManager.default.temporaryDirectory
                    .appendingPathComponent("curfew-tests-\(getpid())", isDirectory: true)
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                    .appendingPathComponent(name)
            }
        #endif
        return SharedPaths.applicationSupport.appendingPathComponent(name)
    }
}
