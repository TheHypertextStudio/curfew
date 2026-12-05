@testable import CurfewKit
import Foundation
import Testing

extension SunriseWakeCoordinatorTests {
    @Test func nextMorningIsScheduledAsSoonAsThisWakePasses() async {
        let effects = Effects()
        let subject = effects.subject()
        let today = plan()
        let tomorrow = plan(offset: 600 + 86400)
        await subject.reconcile(plan: today, enabled: true, onExternalPower: true, now: now)
        for _ in 0 ..< 3 {
            await subject.reconcile(
                plan: today, nextPlan: tomorrow, enabled: true, onExternalPower: true,
                now: today.wakeAt
            )
        }
        #expect(effects.plans == [today, tomorrow])
        #expect(!effects.calls.contains("cancel"))
        #expect(effects.delivery.isActive)

        // Answering Sunrise and then sleeping before the hold ends keeps it.
        try? subject.dismissCurrentOccurrence(at: today.wakeAt.addingTimeInterval(60))
        await subject.reconcile(
            plan: today, nextPlan: tomorrow, enabled: true, onExternalPower: true,
            now: today.wakeAt.addingTimeInterval(61)
        )
        #expect(subject.status == .dismissed)
        #expect(effects.plans == [today, tomorrow])
        #expect(!effects.calls.contains("cancel"))

        // The next reconcile after the hold finds tomorrow already registered.
        await subject.reconcile(
            plan: tomorrow, enabled: true, onExternalPower: true, now: today.holdUntil
        )
        #expect(subject.status == .scheduled)
        #expect(effects.plans == [today, tomorrow])
    }

    @Test func nextMorningStillHonorsBatteryExclusion() async {
        let effects = Effects()
        let subject = effects.subject()
        let today = plan(offset: 0)
        await subject.reconcile(
            plan: today, nextPlan: plan(offset: 86400), enabled: true, onExternalPower: false,
            now: now
        )
        #expect(subject.status == .batteryExcluded)
        #expect(effects.plans.isEmpty)
    }
}
