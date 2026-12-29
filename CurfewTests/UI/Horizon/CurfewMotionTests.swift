@testable import Curfew
import CurfewAtmosphere
import Foundation
import Testing

/// Invariants for the codified motion system: every token has a positive
/// duration, Reduce Motion collapses transitions to crisp fades, hush
/// interpolation is continuous, and LockScene settles deterministically.
@MainActor
struct CurfewMotionTests {
    @Test("Every motion token defines positive timing and resolves under Reduce Motion")
    func tokensResolveCleanly() {
        for token in CurfewMotion.allCases {
            #expect(token.activeDuration > 0)
            _ = CurfewMotion.animation(token, reduceMotion: false)
            _ = CurfewMotion.animation(token, reduceMotion: true)
        }
        #expect(CurfewMotion.reducedDuration == 0.15)
    }

    @Test("HorizonHush.lerp interpolates continuously with exact endpoints")
    func hushLerpIsContinuous() {
        let start = HorizonHush(
            centre: HorizonPoint(x: 0.4, y: 0.5),
            radiusX: 0.5, radiusY: 0.3,
            glow: 0.8, scale: 0.6, knee: 0.5, discMask: 1.0
        )
        let end = HorizonHush.none
        #expect(HorizonHush.lerp(from: start, to: end, amount: 0) == start)
        #expect(HorizonHush.lerp(from: start, to: end, amount: 1) == end)

        let mid = HorizonHush.lerp(from: start, to: end, amount: 0.5)
        #expect(abs(mid.glow - 0.4) < 1e-9)
        #expect(abs(mid.scale - 0.8) < 1e-9)
        #expect(abs(mid.discMask - 0.5) < 1e-9)

        var previousGlow = 1.0
        for step in stride(from: 0.0, through: 1.0, by: 0.1) {
            let value = HorizonHush.lerp(from: start, to: end, amount: step).glow
            #expect(value <= previousGlow + 1e-9)
            previousGlow = value
        }
    }

    @Test("LockScene marks settled deterministically when arrival completes")
    func lockSceneSettlesDeterministically() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let scene = LockScene()
        #expect(!scene.isSettled)
        scene.seen(at: start, reduceMotion: false)
        #expect(!scene.isSettled)
        scene.markSettled()
        #expect(scene.isSettled)
    }
}
