@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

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
        #expect(model.shouldPresentRestScreen)
        #expect(model.restPresentation.layout == .evening)
        #expect(model.reflectionState.eveningDraft.values[prompt.id] == .text("Keep this thought"))
    }
}
