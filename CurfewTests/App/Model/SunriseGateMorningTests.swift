@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// The line on Today that says the Mac cannot wake.
extension SunriseGateTests {
    private func wakeModel(_ status: SunriseWakeCoordinator.Status) throws -> CurfewAppModel {
        let model = try makeModel(now: Self.localDate(19, 12))
        model.restAppearance = RestAppearancePreferences(sunriseWakeEnabled: true)
        working(model)
        model.sunriseStatus = status
        return model
    }

    private func watch(_ model: CurfewAppModel, seconds: Int) {
        let start = model.currentTime
        for second in 0 ... seconds {
            model.sunriseRuntime.observeWakeBlock(at: start.addingTimeInterval(Double(second)))
        }
    }

    @Test("A wake that stays blocked for a minute is said on Today, with the fix")
    func blockedWakeIsSaid() throws {
        let model = try wakeModel(.helperUnavailable)
        watch(model, seconds: 59)
        #expect(model.sunriseWakeNotice == nil)
        watch(model, seconds: 60)
        #expect(model.sunriseWakeNotice?.fix == .protection)

        model.sunriseStatus = .scheduled
        watch(model, seconds: 0)
        #expect(model.sunriseWakeNotice == nil)
    }

    @Test("Battery is mentioned only in the two hours before curfew")
    func batteryIsSaidInTheEvening() throws {
        let model = try wakeModel(.batteryExcluded)
        watch(model, seconds: 60)
        model.currentTime = Self.localDate(19, 19, 59)
        #expect(model.sunriseWakeNotice == nil)
        model.currentTime = Self.localDate(19, 20)
        #expect(model.sunriseWakeNotice != nil)
    }

    @Test("Nothing is said while the wake or Curfew is off")
    func unwantedWakeIsNotSaid() throws {
        let model = try wakeModel(.helperUnavailable)
        watch(model, seconds: 60)
        model.automaticScheduleEnabled = false
        #expect(model.sunriseWakeNotice == nil)
        model.automaticScheduleEnabled = true
        model.restAppearance = RestAppearancePreferences(sunriseWakeEnabled: false)
        #expect(model.sunriseWakeNotice == nil)
    }
}

/// Mornings that do not follow an ordinary unlock.
extension SunriseGateTests {
    @Test("After a day off the gate opens at the usual morning time, not at midnight")
    func dayOffOpensGateInTheMorning() throws {
        let model = try makeModel(now: Self.localDate(19, 0))
        #expect(model.state.phase == .working)
        #expect(!model.reflectionState.isDaybreakPresented)

        model.currentTime = Self.localDate(19, 5, 59)
        model.evaluateReflectionGates(previousPhase: .working)
        #expect(!model.reflectionState.isDaybreakPresented)

        model.currentTime = Self.localDate(19, 6)
        model.evaluateReflectionGates(previousPhase: .working)
        #expect(model.reflectionState.isDaybreakPresented)
    }

    @Test("A remote hold found after a relaunch does not use up that morning's Sunrise")
    func remoteHoldAfterRelaunchKeepsGate() throws {
        // Tuesday at 07:00. The schedule unlocked at 06:00 and a remote hold
        // still locks the Mac, which a relaunch learns only on its first tick.
        let model = try makeModel(now: Self.localDate(20, 7))
        try #require(model.reflectionState.isDaybreakPresented)
        model.refreshDisplayState()
        try #require(model.state.phase == .working)
        model.state = .locked(lockDate: Self.localDate(19, 22), unlockDate: .distantFuture)
        model.evaluateReflectionGates(previousPhase: .working)
        #expect(!model.reflectionState.isDaybreakPresented)

        working(model)
        model.evaluateReflectionGates(previousPhase: .locked)
        #expect(model.reflectionState.isDaybreakPresented)
    }

    @Test("Sunrise shows before an evening close-out that was left unfinished")
    func sunriseBeforeUnfinishedEvening() throws {
        let model = try makeModel()
        try #require(model.reflectionState.isDaybreakPresented)
        let prompt = try #require(model.reflectionState.eveningDraft.prompts.first)
        model.reflectionState.eveningDraft.values[prompt.id] = .text("Keep this thought")
        model.reflectionState.isEveningReflectionPending = true
        #expect(model.restPresentation.layout == .morning)

        model.skipReflection(gate: .morning)
        #expect(model.overlayPlan == OverlayPlan(surface: .none, reflectionWindow: .evening))
        #expect(model.restPresentation.layout == .evening)
        #expect(model.reflectionState.eveningDraft.values[prompt.id] == .text("Keep this thought"))
    }
}
