@testable import CurfewKit
import Foundation
import Testing

struct UpgradeRegistrationPolicyTests {
    private let now = Date(timeIntervalSince1970: 10000)

    private func supervisor(
        observedFor: TimeInterval = 200,
        checkedAgo: TimeInterval? = 3,
        version: String? = nil,
        lockoutActive: Bool = false,
        attempted: String? = nil
    ) -> Bool {
        UpgradeRegistrationPolicy.shouldReregisterSupervisor(
            observedFor: observedFor,
            record: checkedAgo.map {
                SupervisorHealthRecord(
                    lastCheckedAt: now.addingTimeInterval(-$0), bundleVersion: version
                )
            },
            appVersion: "0.0.23", attemptedVersion: attempted,
            lockoutActive: lockoutActive, now: now
        )
    }

    @Test("A supervisor from before the upgrade is registered again")
    func replacesOldSupervisor() {
        #expect(supervisor(version: nil))
        #expect(supervisor(version: "0.0.22"))
    }

    @Test("A current supervisor is left alone")
    func keepsCurrentSupervisor() {
        #expect(!supervisor(version: "0.0.23"))
    }

    @Test("A supervisor gets time to restart itself first")
    func waitsForSelfRestart() {
        #expect(!supervisor(observedFor: 30, version: "0.0.22"))
        #expect(!supervisor(observedFor: 30, checkedAgo: nil))
    }

    @Test("A working supervisor is never removed during a lockout")
    func keepsWorkingSupervisorDuringLockout() {
        #expect(!supervisor(version: "0.0.22", lockoutActive: true))
    }

    @Test("A supervisor that stopped checking in is repaired even during a lockout")
    func repairsDeadSupervisorDuringLockout() {
        #expect(supervisor(checkedAgo: 600, version: "0.0.23", lockoutActive: true))
        #expect(supervisor(checkedAgo: nil, lockoutActive: true))
    }

    @Test("Each app version repairs the supervisor at most once")
    func attemptsOncePerVersion() {
        #expect(!supervisor(version: "0.0.22", attempted: "0.0.23"))
        #expect(supervisor(version: "0.0.22", attempted: "0.0.22"))
    }

    @Test("An unreachable daemon is replaced only outside a lockout, after a grace, once")
    func daemonRules() {
        func decide(
            _ unreachableFor: TimeInterval, lockout: Bool = false, attempted: String? = nil
        ) -> Bool {
            UpgradeRegistrationPolicy.shouldReregisterDaemon(
                unreachableFor: unreachableFor, appVersion: "0.0.23",
                attemptedVersion: attempted, lockoutActive: lockout
            )
        }
        #expect(!decide(60))
        #expect(decide(120))
        #expect(!decide(600, lockout: true))
        #expect(!decide(600, attempted: "0.0.23"))
    }

    @Test("Health records written before version stamping still decode")
    func decodesOldRecords() throws {
        let data = Data(#"{"lastCheckedAt":817701370.1}"#.utf8)
        let record = try JSONDecoder().decode(SupervisorHealthRecord.self, from: data)
        #expect(record.bundleVersion == nil)
    }
}
