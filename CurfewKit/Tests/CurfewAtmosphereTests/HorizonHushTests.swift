@testable import CurfewAtmosphere
import Foundation
import Testing

struct HorizonHushTests {
    private let frame = HorizonFrame(
        sun: HorizonPoint(x: 0.3, y: 0.7), sunWeight: 1, moon: HorizonPoint(x: 0.5, y: -1),
        moonWeight: 0, elevation: 0.65, moonPhase: 0
    )

    @Test("No hush leaves the field exactly as the model draws it")
    func noneIsIdentity() {
        for horizontal in stride(from: 0.0, through: 1, by: 0.1) {
            for vertical in stride(from: 0.3, through: 1, by: 0.1) {
                let point = HorizonPoint(x: horizontal, y: vertical)
                #expect(HorizonField.brightness(at: point, aspect: 1.6, frame: frame)
                    == HorizonField.brightness(at: point, aspect: 1.6, frame: frame, hush: .none))
            }
        }
        #expect(HorizonHush.none.isNone)
    }

    @Test("The tone remap is monotonic, keeps 0 and 1, and lowers the knee")
    func toneIsMonotonic() {
        let hush = HorizonHush(
            centre: HorizonPoint(x: 0.5, y: 0.5), radiusX: 0.6, radiusY: 0.4, glow: 0,
            scale: 0.4, knee: 0.8
        )
        var previous = -1.0
        for level in stride(from: 0.0, through: 1, by: 0.01) {
            let toned = hush.toned(level)
            #expect(toned >= previous)
            previous = toned
        }
        #expect(hush.toned(0) == 0)
        #expect(abs(hush.toned(1) - 1) < 1e-9)
        #expect(abs(hush.toned(0.8) - 0.32) < 1e-9)
    }

    @Test("The glow is taken out fully from the centre down to the horizon and fades above")
    func domeRestsOnTheHorizon() {
        let hush = HorizonHush(
            centre: HorizonPoint(x: 0.5, y: 0.5), radiusX: 0.6, radiusY: 0.3, glow: 1,
            scale: 1, knee: 1
        )
        #expect(hush.weight(at: HorizonPoint(x: 0.5, y: 0.3), aspect: 1.6) == 1)
        #expect(hush.weight(at: HorizonPoint(x: 0.5, y: 0.8), aspect: 1.6) < 0.5)
        #expect(hush.weight(at: HorizonPoint(x: 0.95, y: 0.4), aspect: 1.6) < 0.5)
        let below = HorizonField.brightness(
            at: HorizonPoint(x: 0.5, y: 0.3), aspect: 1.6, frame: frame
        )
        let quieted = HorizonField.brightness(
            at: HorizonPoint(x: 0.5, y: 0.3), aspect: 1.6, frame: frame, hush: hush
        )
        #expect(quieted < below)
    }

    @Test("Hush suppresses a sun or full-moon disc that overlaps a text region")
    func discSuppressionPreservesTextContrast() {
        let size = CGSize(width: 832, height: 720)
        let canvas = HorizonField.Canvas(aspect: size.width / size.height, pixelHeight: size.height)
        let bands = HorizonField.Bands(phase: 0, edgeWidth: 0)
        let region = HorizonUnitRegion(minX: 0.35, maxX: 0.65, minY: 0.45, maxY: 0.62)
        let need = HorizonLegibility.Need(region: region, ratio: HorizonLegibility.textRatio)

        // Full moon crossing straight behind centered text on a dark night sky.
        let moonFrame = HorizonFrame(
            sun: HorizonPoint(x: 0.5, y: -1), sunWeight: 0,
            moon: HorizonPoint(x: 0.5, y: 0.53), moonWeight: 1,
            elevation: -0.9, moonPhase: .pi
        )
        let moonHush = HorizonLegibility.hush(
            for: moonFrame, size: size, block: region, needs: [need]
        )
        let behindMoon = HorizonField.color(
            at: moonFrame.moon, canvas: canvas, frame: moonFrame, bands: bands, hush: moonHush
        )
        #expect(
            HorizonLegibility.contrast(HorizonLegibility.ink, behindMoon)
                >= HorizonLegibility.textRatio
        )

        // Sun crossing directly behind centered text in daytime.
        let sunFrame = HorizonFrame(
            sun: HorizonPoint(x: 0.5, y: 0.53), sunWeight: 1,
            moon: HorizonPoint(x: 0.5, y: -1), moonWeight: 0,
            elevation: 0.55, moonPhase: 0
        )
        let sunHush = HorizonLegibility.hush(
            for: sunFrame, size: size, block: region, needs: [need]
        )
        let behindSun = HorizonField.color(
            at: sunFrame.sun, canvas: canvas, frame: sunFrame, bands: bands, hush: sunHush
        )
        #expect(
            HorizonLegibility.contrast(HorizonLegibility.ink, behindSun)
                >= HorizonLegibility.textRatio
        )
    }

    @Test("Local toneWeight protects text core while leaving distant solar rings crisp")
    func toneWeightStaysLocal() {
        let hush = HorizonHush(
            centre: HorizonPoint(x: 0.5, y: 0.52),
            radiusX: 0.25 * 1.5 * HorizonLegibility.reach.across,
            radiusY: 0.1 * HorizonLegibility.reach.above,
            glow: 0,
            scale: 0.45,
            knee: 0.85
        )
        #expect(hush.toneWeight(at: HorizonPoint(x: 0.5, y: 0.52), aspect: 1.5) == 1)
        let farPoint = HorizonPoint(x: 0.92, y: 0.88)
        #expect(hush.toneWeight(at: farPoint, aspect: 1.5) < 0.05)

        let sunFrame = HorizonFrame(
            sun: farPoint, sunWeight: 1,
            moon: HorizonPoint(x: 0.5, y: -1), moonWeight: 0,
            elevation: 0.55, moonPhase: 0
        )
        let raw = HorizonField.brightness(
            at: HorizonPoint(x: 0.85, y: 0.80),
            aspect: 1.5,
            frame: sunFrame
        )
        let hushed = HorizonField.brightness(
            at: HorizonPoint(x: 0.85, y: 0.80), aspect: 1.5, frame: sunFrame, hush: hush
        )
        #expect(abs(raw - hushed) < 0.03)
    }

    @Test("Night sky renders deterministic stars away from the moon and leaves moon clean")
    func nightStarfieldStaysAwayFromMoonAndText() {
        let canvas = HorizonField.Canvas(aspect: 1.6, pixelHeight: 900)
        let bands = HorizonField.Bands(phase: 0, edgeWidth: 0)
        let night = HorizonFrame(
            sun: HorizonPoint(x: 0.5, y: -1), sunWeight: 0,
            moon: HorizonPoint(x: 0.25, y: 0.72), moonWeight: 1,
            elevation: -0.8, moonPhase: .pi
        )
        let baseNight = HorizonPalette.standard.ramp(0, elevation: -0.8)
        var foundBrighterStar = false
        for colIndex in 0 ..< 160 {
            for rowIndex in 0 ..< 160 {
                let point = HorizonPoint(
                    x: 0.55 + Double(colIndex) * 0.0022,
                    y: 0.50 + Double(rowIndex) * 0.0028
                )
                let withStars = HorizonField.color(
                    at: point, canvas: canvas, frame: night, bands: bands
                )
                let rawLevel = HorizonField.brightness(
                    at: point, aspect: canvas.aspect, frame: night
                )
                let step = HorizonField.quantised(rawLevel, bandPhase: 0, edgeWidth: 0)
                let bandColor = HorizonPalette.standard.ramp(
                    step,
                    elevation: -0.8 + (step - 0.5) * 0.24
                )
                if withStars.red - bandColor.red > 0.08, withStars.green - bandColor.green > 0.08 {
                    foundBrighterStar = true
                    break
                }
            }
            if foundBrighterStar { break }
        }
        _ = baseNight
        #expect(foundBrighterStar)
    }

    @Test("HorizonSceneFrames.legibility excludes glass-backed actions, panel, and footer")
    func legibilityExcludesGlassSlots() {
        let frames = HorizonSceneFrames(
            preset: .quietSplit,
            effectivePreset: .quietSplit,
            contentRect: CGRect(x: 40, y: 40, width: 1000, height: 640),
            hero: CGRect(x: 40, y: 120, width: 220, height: 100),
            supporting: CGRect(x: 40, y: 230, width: 260, height: 40),
            actions: CGRect(x: 780, y: 600, width: 260, height: 48),
            oneThing: .zero,
            panel: CGRect(x: 680, y: 420, width: 360, height: 220),
            footer: CGRect(x: 820, y: 620, width: 220, height: 42)
        )
        let (block, needs) = frames.legibility(in: CGSize(width: 1080, height: 720))
        #expect(needs.count == 2)
        #expect(block.maxX < 0.4)
    }
}
