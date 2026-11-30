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
        BundleHandoffPolicy(launched: launched, launchedVersion: "0.0.21")
    }

    @Test("An unchanged executable keeps the service running without verification")
    func unchangedExecutableStays() {
        var policy = policy()
        var verifications = 0
        for _ in 0 ..< 3 {
            let decision = policy.shouldHandOff(current: launched, lockoutActive: false) {
                verifications += 1
                return ReplacementBundle(version: "0.0.21")
            }
            #expect(!decision)
        }
        #expect(verifications == 0)
    }

    @Test("A replaced executable hands off once it holds still for two observations")
    func replacementSettlesThenHandsOff() {
        var policy = policy()
        let first = policy.shouldHandOff(current: replaced, lockoutActive: false) {
            ReplacementBundle(version: "0.0.22")
        }
        let second = policy.shouldHandOff(current: replaced, lockoutActive: false) {
            ReplacementBundle(version: "0.0.22")
        }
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
            let decision = policy.shouldHandOff(current: partial, lockoutActive: false) {
                ReplacementBundle(version: "0.0.22")
            }
            #expect(!decision)
        }
    }

    @Test("A deleted bundle never stops the running service")
    func missingExecutableStays() {
        var policy = policy()
        for _ in 0 ..< 4 {
            let decision = policy.shouldHandOff(current: nil, lockoutActive: true) {
                ReplacementBundle(version: "0.0.22")
            }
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
                return observation < 6 ? nil : ReplacementBundle(version: "0.0.22")
            }
            accepted = accepted || decision
        }
        #expect(accepted)
        // Full-bundle signature checks are spaced out instead of run on every observation.
        #expect(verifications < observations - 1)
    }

    @Test("An active lockout accepts the same or a newer build", arguments: [
        "0.0.21", "0.0.22", "0.0.100", "0.1.0"
    ])
    func lockoutAcceptsUpgrades(version: String) {
        var policy = policy()
        _ = policy.shouldHandOff(current: replaced, lockoutActive: true) {
            ReplacementBundle(version: version)
        }
        let decision = policy.shouldHandOff(current: replaced, lockoutActive: true) {
            ReplacementBundle(version: version)
        }
        #expect(decision)
    }

    @Test("An active lockout refuses an older build until the lockout ends")
    func lockoutRefusesDowngrade() {
        var policy = policy()
        let older = { ReplacementBundle(version: "0.0.9") }
        for _ in 0 ..< 8 {
            let decision = policy.shouldHandOff(
                current: replaced,
                lockoutActive: true,
                verify: older
            )
            #expect(!decision)
        }
        var accepted = false
        for _ in 0 ..< 8 {
            let decision = policy.shouldHandOff(
                current: replaced, lockoutActive: false, verify: older
            )
            accepted = accepted || decision
        }
        #expect(accepted)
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
            verify: { application, _ in
                BundleVersion.read(application: application).map(ReplacementBundle.init)
            }
        ))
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
        let midway = monitor.shouldHandOff(lockoutActive: true)
        #expect(!midway)
        try FileManager.default.moveItem(at: staged.application, to: installed.application)

        let first = monitor.shouldHandOff(lockoutActive: true)
        let second = monitor.shouldHandOff(lockoutActive: true)
        #expect(!first)
        #expect(second)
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

    @Test("A bundle that satisfies both requirements reports its version")
    func acceptsSignedBundle() throws {
        let replacement = verifier.verify(
            applicationURL: calculator,
            executableURL: calculator.appendingPathComponent("Contents/MacOS/Calculator")
        )
        #expect(try #require(replacement).version == BundleVersion.read(application: calculator))
    }

    @Test("A bundle signed for another identity is refused")
    func refusesForeignIdentity() {
        let foreign = ReplacementBundleVerifier(
            applicationRequirement: "anchor apple and identifier \"com.apple.TextEdit\"",
            executableRequirement: "anchor apple and identifier \"com.apple.calculator\""
        )
        #expect(foreign.verify(
            applicationURL: calculator,
            executableURL: calculator.appendingPathComponent("Contents/MacOS/Calculator")
        ) == nil)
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
        #expect(verifier.verify(
            applicationURL: copy,
            executableURL: copy.appendingPathComponent("Contents/MacOS/Calculator")
        ) == nil)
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
