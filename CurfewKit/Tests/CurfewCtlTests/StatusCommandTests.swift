@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct StatusCommandTests {
    @Test("Disarmed observed state cannot be printed as a scheduled lock")
    func disarmedStatusIsUnknown() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let observation = CurfewObservedStatus(
            evaluation: .locked(
                lockDate: now,
                unlockDate: now.addingTimeInterval(300)
            ),
            observedAt: now,
            enforcementRunning: false,
            ownsLockout: false
        )

        let payload = try StatusCommand.jsonObject(from: observation)

        #expect(payload["phase"] as? String == "unknown")
        #expect(payload["lock_date"] == nil)
        #expect(payload["unlock_date"] == nil)
        #expect(payload["remaining_seconds"] == nil)
    }

    @Test(
        "Status surfaces health, override end, active gate, and disk context without creating DBs"
    )
    func statusJSONAndPlainSurfaceHealthGateOverrideAndDiskContext() throws {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let overrideEnd = now.addingTimeInterval(900)
        let observation = CurfewObservedStatus(
            evaluation: CurfewEvaluation(
                phase: .warning,
                warningStage: .fifteenMinutes,
                minutesRemaining: 15,
                canRequestExtension: true,
                lockDate: overrideEnd,
                unlockDate: now.addingTimeInterval(3600)
            ),
            observedAt: now,
            enforcementRunning: true,
            ownsLockout: true,
            protectionHealthy: true,
            overrideEndsAt: overrideEnd,
            activeGate: "sunrise"
        )
        let context = StatusContext(
            protectedWorkClaimsCount: 2,
            breakGlassActive: true,
            oneThing: StatusOneThing(text: "Ship status parity", done: true)
        )

        let payload = try StatusCommand.jsonObject(from: observation, context: context)
        let health = try #require(payload["health"] as? [String: Any])
        #expect(health["status"] as? String == "healthy")
        #expect(payload["active_gate"] as? String == "sunrise")
        #expect(payload["override_ends_at"] is String)
        #expect(payload["protected_work_claims"] as? Int == 2)
        #expect(payload["break_glass_active"] as? Bool == true)
        let oneThing = try #require(payload["one_thing"] as? [String: Any])
        #expect(oneThing["text"] as? String == "Ship status parity")
        #expect(oneThing["done"] as? Bool == true)

        let plain = StatusCommand.formatPlain(status: observation, context: context)
        #expect(plain.contains("Gate: sunrise"))
        #expect(plain.contains("Override ends at:"))
        #expect(plain.contains("Protected work: 2 active claim(s)"))
        #expect(plain.contains("Break-glass: active"))
        #expect(plain.contains("One thing: [done] Ship status parity"))
    }
}
