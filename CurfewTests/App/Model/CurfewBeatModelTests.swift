@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// The model's beat, read from its live state rather than from flags each
/// surface checks on its own.
extension SunriseGateTests {
    @Test("A cold start into an unresolved Sunrise is the Sunrise beat")
    func coldStartIsSunriseBeat() throws {
        let model = try makeModel(now: Self.localDate(19, 8, 53))
        try #require(model.reflectionState.isDaybreakPresented)
        guard case .sunrise(let sunrise) = model.beat else {
            Issue.record("Expected Sunrise, got \(model.beat)")
            return
        }
        #expect(sunrise.pageCount == model.sunriseRuntime.pages.count)
        #expect(sunrise.pageIndex == 0)
        #expect(model.beat.isCovering)
        #expect(model.menuBarGlyphState == .sunrise)
    }

    @Test("Starting the day ends the Sunrise beat")
    func resolvingSunriseGoesOffstage() throws {
        let model = try makeModel()
        try #require(model.beat.isSunrise)
        model.skipReflection(gate: .morning)
        #expect(model.beat == .offstage)
        #expect(!model.shouldPresentRestScreen)
        #expect(model.menuBarGlyphState != .sunrise)
    }

    @Test("A disarmed Curfew never draws the lock, even in a locked phase")
    func disarmedLockIsOffstage() throws {
        let model = try makeModel()
        model.skipReflection(gate: .morning)
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .none, minutesRemaining: 0,
            canRequestExtension: false, lockDate: Self.localDate(19, 8), unlockDate: nil
        )
        #expect(!model.isEnforcementRunning)
        #expect(model.beat == .offstage)
        #expect(!model.shouldPresentRestScreen)
    }

    @Test("An unfinished evening carries into the morning ahead of Sunrise")
    func eveningCarriesBehindSunrise() throws {
        let model = try makeModel()
        let prompt = try #require(model.reflectionState.eveningDraft.prompts.first)
        model.reflectionState.eveningDraft.values[prompt.id] = .text("Keep this thought")
        model.reflectionState.isEveningReflectionPending = true
        #expect(model.beat.isEvening)
        #expect(model.beat.panel == .eveningReflection)
        model.skipReflection(gate: .evening)
        #expect(model.beat.isSunrise)
    }
}
