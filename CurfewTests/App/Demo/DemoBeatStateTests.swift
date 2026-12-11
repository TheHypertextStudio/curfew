@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Each rest demo state stands for one beat of the day's script, so a person
/// or a UI test can put the stage in any beat with `CURFEW_DEMO_STATE`.
@MainActor
struct DemoBeatStateTests {
    private static func beat(for review: DemoReviewState) -> CurfewBeat {
        let model = CurfewAppModel.demoModel()
        model.applyDemoReviewState(review)
        #expect(!model.isEnforcementRunning)
        return model.beat
    }

    @Test("rest-dusk is the last minutes before curfew, with the dim and the notice")
    func duskState() {
        guard case .dusk(let dusk) = Self.beat(for: .restDusk) else {
            Issue.record("rest-dusk should be dusk")
            return
        }
        #expect(dusk.showsBackdrop)
        #expect(dusk.notice != nil)
    }

    @Test("rest-continuity is the night arriving with its close-out")
    func curfewState() {
        let beat = Self.beat(for: .restContinuity)
        #expect(beat.isCurfew)
        #expect(beat.panel == .eveningReflection)
    }

    @Test("rest-night is the quiet night")
    func nightState() {
        let beat = Self.beat(for: .restNight)
        #expect(beat.isCurfew)
        #expect(beat.panel == .none)
    }

    @Test("rest-evening is last night's unfinished close-out after the unlock")
    func eveningState() {
        #expect(Self.beat(for: .restEvening).isEvening)
    }

    @Test("rest-morning is the Sunrise gate")
    func sunriseState() {
        #expect(Self.beat(for: .restMorning).isSunrise)
    }
}
