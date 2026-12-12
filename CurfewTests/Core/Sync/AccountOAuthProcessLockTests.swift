@testable import Curfew
import Darwin
import Foundation
import XCTest

@MainActor
final class AccountOAuthProcessLockTests: XCTestCase {
    func testSeparateAuthenticationSessionsAreSingleFlight() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        setenv("CURFEW_TEST_OAUTH_LOCK_PATH", root.appendingPathComponent("oauth.lock").path, 1)
        defer { unsetenv("CURFEW_TEST_OAUTH_LOCK_PATH") }
        let first = AccountOAuthAuthenticationGate()
        let second = AccountOAuthAuthenticationGate()
        try first.begin()
        defer { first.finish() }

        XCTAssertThrowsError(try second.begin()) { error in
            guard case AccountOAuthEnrollmentError.authenticationInProgress = error else {
                return XCTFail("Expected an active sign-in error")
            }
        }
    }

    func testAnotherProcessBlocksSignInAndCrashReleasesTheLock() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let lock = root.appendingPathComponent("oauth.lock")
        setenv("CURFEW_TEST_OAUTH_LOCK_PATH", lock.path, 1)
        defer { unsetenv("CURFEW_TEST_OAUTH_LOCK_PATH") }
        let child = Process()
        // Perl ships with macOS itself; /usr/bin/python3 is only a shim that
        // fails on a Mac whose Xcode carries no Python, such as CI's.
        child.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        child.arguments = ["-e", """
        use Fcntl qw(:flock O_CREAT O_RDWR);
        sysopen(my $fh, $ARGV[0], O_CREAT | O_RDWR, 0600) or die;
        flock($fh, LOCK_EX) or die;
        $| = 1; print "1";
        my @rest = <STDIN>;
        """, lock.path]
        let output = Pipe()
        let input = Pipe()
        child.standardOutput = output
        child.standardInput = input
        try child.run()
        defer {
            if child.isRunning {
                child.terminate()
            }
            child.waitUntilExit()
        }
        XCTAssertEqual(output.fileHandleForReading.readData(ofLength: 1), Data("1".utf8))
        let gate = AccountOAuthAuthenticationGate()
        XCTAssertThrowsError(try gate.begin())
        gate.finish()

        child.terminate()
        child.waitUntilExit()
        XCTAssertNoThrow(try gate.begin())
        gate.finish()
    }

    func testLockRefusesSymlink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let lock = root.appendingPathComponent("oauth.lock")
        try FileManager.default.createSymbolicLink(at: lock, withDestinationURL: root)
        setenv("CURFEW_TEST_OAUTH_LOCK_PATH", lock.path, 1)
        defer { unsetenv("CURFEW_TEST_OAUTH_LOCK_PATH") }
        let gate = AccountOAuthAuthenticationGate()
        XCTAssertThrowsError(try gate.begin())
        gate.finish()
    }

    func testLockRefusesDirectoryOwnedByAnotherUser() throws {
        setenv("CURFEW_TEST_OAUTH_LOCK_PATH", "/private/etc/hosts", 1)
        defer { unsetenv("CURFEW_TEST_OAUTH_LOCK_PATH") }
        let gate = AccountOAuthAuthenticationGate()

        XCTAssertThrowsError(try gate.begin())
        gate.finish()
    }

    func testLockRefusesWorldWritableDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: root.path)
        setenv("CURFEW_TEST_OAUTH_LOCK_PATH", root.appendingPathComponent("oauth.lock").path, 1)
        defer { unsetenv("CURFEW_TEST_OAUTH_LOCK_PATH") }
        let gate = AccountOAuthAuthenticationGate()

        XCTAssertThrowsError(try gate.begin())
        gate.finish()
    }
}
