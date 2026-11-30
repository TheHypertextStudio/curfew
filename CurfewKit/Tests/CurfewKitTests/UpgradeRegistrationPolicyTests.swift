@testable import CurfewKit
import Foundation
import Testing

struct UpgradeRegistrationPolicyTests {
    private let now = Date(timeIntervalSince1970: 10000)

    private func record(
        checkedAgo: TimeInterval = 3, version: String? = nil
    ) -> SupervisorHealthRecord {
        SupervisorHealthRecord(
            lastCheckedAt: now.addingTimeInterval(-checkedAgo), bundleVersion: version
        )
    }

    private func fault(_ record: SupervisorHealthRecord?) -> SupervisorFault? {
        SupervisorFault(record: record, appVersion: "0.0.23", now: now)
    }

    @Test("A supervisor is faulty when silent or running another version")
    func classifiesSupervisor() {
        #expect(fault(record(version: nil)) == .outdated)
        #expect(fault(record(version: "0.0.22")) == .outdated)
        #expect(fault(record(version: "0.0.23")) == nil)
        #expect(fault(record(checkedAgo: 600, version: "0.0.23")) == .silent)
        #expect(fault(nil) == .silent)
    }

    @Test("Only a fault seen without interruption accumulates time")
    func measuresContinuousFaults() {
        var observation = ContinuousFault<SupervisorFault>()
        var duration: TimeInterval = 0
        for offset in stride(from: 0.0, through: 100, by: 5) {
            duration = observation.observe(.silent, at: now.addingTimeInterval(offset))
        }
        #expect(duration == 100)
        // The Mac slept: nothing is known about the time in between.
        let woke = observation.observe(.silent, at: now.addingTimeInterval(4000))
        #expect(woke == 0)
        let changed = observation.observe(.outdated, at: now.addingTimeInterval(4005))
        #expect(changed == 0)
        let healthy = observation.observe(nil, at: now.addingTimeInterval(4010))
        #expect(healthy == 0)
        let again = observation.observe(.outdated, at: now.addingTimeInterval(4015))
        #expect(again == 0)
        let rolledBack = observation.observe(.outdated, at: now)
        #expect(rolledBack == 0)
    }

    @Test("A helper is registered again after a grace, outside a lockout, once per version")
    func repairRules() {
        func decide(
            _ faultFor: TimeInterval, lockout: Bool = false, attempted: String? = nil
        ) -> Bool {
            UpgradeRegistrationPolicy.shouldReregister(
                faultFor: faultFor, grace: UpgradeRegistrationPolicy.supervisorGrace,
                appVersion: "0.0.23", attemptedVersion: attempted, lockoutActive: lockout
            )
        }
        #expect(!decide(60))
        #expect(decide(90))
        #expect(!decide(600, lockout: true))
        #expect(!decide(600, attempted: "0.0.23"))
        #expect(decide(600, attempted: "0.0.22"))
    }

    @Test("Health records written before version stamping still decode")
    func decodesOldRecords() throws {
        let data = Data(#"{"lastCheckedAt":817701370.1}"#.utf8)
        let record = try JSONDecoder().decode(SupervisorHealthRecord.self, from: data)
        #expect(record.bundleVersion == nil)
    }
}
