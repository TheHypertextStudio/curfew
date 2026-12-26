@testable import CurfewKit
import Foundation
import Testing

struct BundleHandoffPolicyTests {
    private let launched = ExecutableFileIdentity(
        device: 1, inode: 10, size: 100, modifiedNanoseconds: 1000
    )
    private let replaced = ExecutableFileIdentity(
        device: 1, inode: 11, size: 120, modifiedNanoseconds: 2000
    )

    private func policy() -> BundleHandoffPolicy {
        BundleHandoffPolicy(launched: launched)
    }

    @Test("An unchanged executable keeps the service running without verification")
    func unchangedExecutableStays() {
        var policy = policy()
        var verifications = 0
        for _ in 0 ..< 3 {
            let decision = policy.shouldHandOff(current: launched, lockoutActive: false) {
                verifications += 1
                return true
            }
            #expect(!decision)
        }
        #expect(verifications == 0)
    }

    @Test("A replaced executable hands off once it holds still for two observations")
    func replacementSettlesThenHandsOff() {
        var policy = policy()
        let first = policy.shouldHandOff(current: replaced, lockoutActive: false) { true }
        let second = policy.shouldHandOff(current: replaced, lockoutActive: false) { true }
        #expect(!first)
        #expect(second)
    }

    @Test("An executable still being copied restarts the settling period")
    func changingExecutableWaits() {
        var policy = policy()
        for size in [Int64(10), 20, 30] {
            let partial = ExecutableFileIdentity(
                device: 1, inode: 11, size: size, modifiedNanoseconds: size
            )
            let decision = policy.shouldHandOff(current: partial, lockoutActive: false) { true }
            #expect(!decision)
        }
    }

    @Test("A deleted bundle never stops the running service")
    func missingExecutableStays() {
        var policy = policy()
        for _ in 0 ..< 4 {
            let decision = policy.shouldHandOff(current: nil, lockoutActive: false) { true }
            #expect(!decision)
        }
    }

    @Test("A replacement that fails verification is refused and retried later")
    func unverifiedReplacementIsRetried() {
        var policy = policy()
        var verifications = 0
        var accepted = false
        let observations = 12
        for observation in 0 ..< observations {
            let decision = policy.shouldHandOff(current: replaced, lockoutActive: false) {
                verifications += 1
                return observation >= 6
            }
            accepted = accepted || decision
        }
        #expect(accepted)
        // Full-bundle signature checks are spaced out instead of run on every observation.
        #expect(verifications < observations - 1)
    }

    /// Between the exit and launchd's restart, the files can be deleted. A
    /// running helper keeps enforcing without them.
    @Test("An active lockout keeps the running helper, and the handoff settles afresh after it")
    func lockoutDefersHandoff() {
        var policy = policy()
        for _ in 0 ..< 6 {
            let decision = policy.shouldHandOff(current: replaced, lockoutActive: true) { true }
            #expect(!decision)
        }
        let first = policy.shouldHandOff(current: replaced, lockoutActive: false) { true }
        let second = policy.shouldHandOff(current: replaced, lockoutActive: false) { true }
        #expect(!first)
        #expect(second)
    }
}

struct BundleHandoffMonitorTests {
    @Test("Renaming a new bundle over the installed one is detected on the real file system")
    func detectsRenamedBundle() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("handoff-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let installed = try Self.makeBundle(
            at: root.appendingPathComponent("Curfew.app"),
            version: "0.0.21",
            payload: "old"
        )
        var monitor = try #require(BundleHandoffMonitor(
            executableURL: installed.executable,
            applicationURL: installed.application,
            verify: { application, _ in BundleVersion.read(application: application) != nil }
        ))
        #expect(monitor.launchedVersion == "0.0.21")
        let unchanged = monitor.shouldHandOff(lockoutActive: false)
        #expect(!unchanged)

        let staged = try Self.makeBundle(
            at: root.appendingPathComponent("Staged.app"),
            version: "0.0.22",
            payload: "new binary"
        )
        try FileManager.default.moveItem(
            at: installed.application, to: root.appendingPathComponent("Trashed.app")
        )
        let midway = monitor.shouldHandOff(lockoutActive: false)
        #expect(!midway)
        try FileManager.default.moveItem(at: staged.application, to: installed.application)

        let first = monitor.shouldHandOff(lockoutActive: false)
        let second = monitor.shouldHandOff(lockoutActive: false)
        #expect(!first)
        #expect(second)
    }

    @Test("Only a trusted copy counts as a replacement, and each copy is checked once")
    func recognizesATrustedReplacement() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("replaced-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let installed = try Self.makeBundle(
            at: root.appendingPathComponent("Curfew.app"), version: "0.0.21", payload: "old"
        )
        var checks = 0
        var monitor = try #require(BundleHandoffMonitor(
            executableURL: installed.executable,
            applicationURL: installed.application,
            verify: { application, _ in
                checks += 1
                return BundleVersion.read(application: application) == "0.0.23"
            }
        ))
        let unchanged = monitor.isReplacedByTrustedCopy()
        #expect(!unchanged)

        try FileManager.default.removeItem(at: installed.application)
        let absent = monitor.isReplacedByTrustedCopy()
        #expect(!absent)
        #expect(checks == 0)

        _ = try Self.makeBundle(at: installed.application, version: "0.0.22", payload: "untrusted")
        let untrusted = monitor.isReplacedByTrustedCopy()
        #expect(!untrusted)

        try FileManager.default.removeItem(at: installed.application)
        _ = try Self.makeBundle(at: installed.application, version: "0.0.23", payload: "trusted")
        let trusted = monitor.isReplacedByTrustedCopy()
        let again = monitor.isReplacedByTrustedCopy()
        #expect(trusted)
        #expect(again)
        #expect(checks == 2)
    }

    @Test("The version comes from disk, not from a cached bundle object")
    func readsVersionFromDisk() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("version-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Curfew.app")
        _ = try Self.makeBundle(at: app, version: "0.0.21", payload: "a")
        #expect(BundleVersion.read(application: app) == "0.0.21")
        _ = try Self.makeBundle(at: app, version: "0.0.22", payload: "b")
        #expect(BundleVersion.read(application: app) == "0.0.22")
        #expect(BundleVersion.read(application: root) == nil)
    }

    private static func makeBundle(
        at application: URL, version: String, payload: String
    ) throws -> (application: URL, executable: URL) {
        let resources = application.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let executable = resources.appendingPathComponent("curfew-daemon")
        try Data(payload.utf8).write(to: executable, options: .atomic)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleVersion": version], format: .xml, options: 0
        )
        try info.write(
            to: application.appendingPathComponent("Contents/Info.plist"), options: .atomic
        )
        return (application, executable)
    }
}

/// Apple-signed system code stands in for a Developer ID bundle, which test hosts cannot mint.
struct ReplacementBundleVerifierTests {
    private let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    private var verifier: ReplacementBundleVerifier {
        ReplacementBundleVerifier(
            applicationRequirement: "anchor apple and identifier \"com.apple.calculator\"",
            executableRequirement: "anchor apple and identifier \"com.apple.calculator\""
        )
    }

    @Test("A bundle that satisfies both requirements is accepted")
    func acceptsSignedBundle() {
        #expect(verifier.verify(
            applicationURL: calculator,
            executableURL: calculator.appendingPathComponent("Contents/MacOS/Calculator")
        ))
    }

    @Test("A bundle signed for another identity is refused")
    func refusesForeignIdentity() {
        let foreign = ReplacementBundleVerifier(
            applicationRequirement: "anchor apple and identifier \"com.apple.TextEdit\"",
            executableRequirement: "anchor apple and identifier \"com.apple.calculator\""
        )
        #expect(!foreign.verify(
            applicationURL: calculator,
            executableURL: calculator.appendingPathComponent("Contents/MacOS/Calculator")
        ))
    }

    @Test("A tampered bundle is refused")
    func refusesTamperedBundle() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("tamper-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let copy = root.appendingPathComponent("Calculator.app")
        try FileManager.default.copyItem(at: calculator, to: copy)
        try Data("tampered".utf8).write(
            to: copy.appendingPathComponent("Contents/Info.plist"), options: .atomic
        )
        #expect(!verifier.verify(
            applicationURL: copy,
            executableURL: copy.appendingPathComponent("Contents/MacOS/Calculator")
        ))
    }

    @Test("Production requirements pin the signing team and both role identifiers")
    func productionRequirements() throws {
        let identity = try #require(DaemonSigningIdentity(
            flavor: .production, teamIdentifier: "T95VDD3A4W"
        ))
        let supervisor = ReplacementBundleVerifier(
            identity: identity, executableIdentifier: "curfew-supervisor"
        )
        #expect(supervisor.applicationRequirement == identity.clientRequirement)
        #expect(supervisor.executableRequirement.contains("T95VDD3A4W"))
        #expect(supervisor.executableRequirement.hasSuffix("identifier \"curfew-supervisor\""))
    }
}
