@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

struct CurfewWidgetSkyTests {
    private struct WidgetSizeCase {
        let name: String
        let size: CGSize
        let isMedium: Bool
    }

    private let clock: (Date) -> String = { _ in "6:00 PM" }

    @Test("Sky mood and status symbol map daytime and warning phases")
    func dayAndWarningSkyMoods() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let highWork = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 408, lockDate: now, unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        let highFrame = highWork.skyMood.horizonFrame(isMedium: true, date: now)
        #expect(highFrame.elevation > 0.35)
        #expect(highFrame.sunWeight == 1)
        #expect(highFrame.moonWeight == 0)
        #expect(highFrame.sun.y > 0.65)
        #expect(highFrame.sun.x > 0.60)
        #expect(!highWork.skyMood.isNight)
        #expect(highWork.statusSymbol == "sunset")

        let lowWork = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 58, lockDate: now, unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        let lowFrame = lowWork.skyMood.horizonFrame(isMedium: true, date: now)
        #expect((0.06 ..< 0.28).contains(lowFrame.elevation))
        #expect(lowFrame.sun.y < highFrame.sun.y)
        #expect(lowFrame.sun.x > highFrame.sun.x)
        #expect(!lowWork.skyMood.isNight)

        let warning = CurfewWidgetPresentation(
            phase: "warning", minutesRemaining: 10, lockDate: now, unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        let warningFrame = warning.skyMood.horizonFrame(isMedium: true, date: now)
        #expect((-0.05 ... 0.08).contains(warningFrame.elevation))
        #expect((0.26 ... 0.36).contains(warningFrame.sun.y))
        #expect(warningFrame.sunWeight == 1)
        #expect(warningFrame.moonWeight == 0)
        #expect(!warning.skyMood.isNight)
        #expect(warning.statusSymbol == "sunset")
    }

    @Test("Sky mood and status symbol map locked, released, day off, and paused phases")
    func nightReleaseAndPausedSkyMoods() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let locked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: now,
            timeFormatter: clock
        )
        let lockedFrame = locked.skyMood.horizonFrame(isMedium: true, date: now)
        #expect(lockedFrame.elevation < -0.5)
        #expect(lockedFrame.sunWeight == 0)
        #expect(lockedFrame.moonWeight == 1)
        #expect(lockedFrame.moon.y > 0.65)
        #expect(lockedFrame.moonPhase == HorizonMoment.moonPhaseAngle(at: now))
        #expect(locked.skyMood.isNight)
        #expect(locked.statusSymbol == "sunrise")

        let lockedNoUnlock = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: nil
        )
        #expect(lockedNoUnlock.statusSymbol == "moon.stars")

        let released = CurfewWidgetPresentation(
            phase: "released", minutesRemaining: 0, lockDate: nil, unlockDate: now,
            timeFormatter: clock
        )
        let releasedFrame = released.skyMood.horizonFrame(isMedium: true, date: now)
        #expect((0.02 ... 0.10).contains(releasedFrame.elevation))
        #expect(releasedFrame.sunWeight > 0)
        #expect(releasedFrame.moonWeight == 0)
        #expect(!released.skyMood.isNight)
        #expect(released.statusSymbol == "lock.open")

        let dayOff = CurfewWidgetPresentation(
            phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil
        )
        let dayOffFrame = dayOff.skyMood.horizonFrame(isMedium: true, date: now)
        #expect(dayOffFrame.elevation >= 0.65)
        #expect(dayOffFrame.sunWeight == 1)
        #expect(dayOffFrame.moonWeight == 0)
        #expect(!dayOff.skyMood.isNight)
        #expect(dayOff.statusSymbol == "sun.max")

        let paused = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 120, lockDate: now, unlockDate: nil,
            isCountdownPaused: true, timeFormatter: clock
        )
        #expect(paused.isPaused)
        #expect(paused.skyMood.isPaused)
        #expect(paused.statusSymbol == "pause.circle")
    }

    @Test("HorizonField with HorizonHush keeps widget text legible across palettes and sizes")
    func horizonFieldContrastGuarantees() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let moods: [(String, CurfewWidgetSkyMood)] = [
            ("working-high", .init(phase: .working, sunHeight: 0.85, isPaused: false)),
            ("working-low", .init(phase: .working, sunHeight: 0.12, isPaused: false)),
            ("warning", .init(phase: .warning, sunHeight: 0.02, isPaused: false)),
            ("locked", .init(phase: .locked, sunHeight: nil, isPaused: false)),
            ("released", .init(phase: .released, sunHeight: 1, isPaused: false)),
            ("day-off", .init(phase: .dayOff, sunHeight: 1, isPaused: false))
        ]
        let sizes = [
            WidgetSizeCase(name: "small", size: CGSize(width: 170, height: 170), isMedium: false),
            WidgetSizeCase(name: "medium", size: CGSize(width: 364, height: 170), isMedium: true)
        ]
        for choice in RestAppearancePreferences.Palette.allCases {
            let palette = HorizonPalette(choice)
            for sizeCase in sizes {
                let regions = CurfewWidgetSky.textRegions(
                    in: sizeCase.size, isMedium: sizeCase.isMedium
                )
                let canvas = HorizonField.Canvas(
                    aspect: sizeCase.size.width / sizeCase.size.height,
                    pixelHeight: sizeCase.size.height
                )
                for (moodName, mood) in moods {
                    let frame = mood.horizonFrame(isMedium: sizeCase.isMedium, date: now)
                    let hush = CurfewWidgetSky.hush(
                        for: frame, size: sizeCase.size,
                        isMedium: sizeCase.isMedium, palette: palette
                    )
                    for need in regions.needs {
                        let minRatio = Self.lowestContrast(
                            in: need.region, frame: frame, canvas: canvas,
                            palette: palette, hush: hush
                        )
                        #expect(
                            minRatio >= need.ratio,
                            "\(choice.rawValue)/\(sizeCase.name)/\(moodName) \(minRatio)"
                        )
                    }
                }
            }
        }
    }

    private static func lowestContrast(
        in region: HorizonUnitRegion,
        frame: HorizonFrame,
        canvas: HorizonField.Canvas,
        palette: HorizonPalette,
        hush: HorizonHush
    ) -> Double {
        var least = Double.infinity
        for phase in [0.0, 0.25, 0.5, 0.75] {
            for column in 0 ... 12 {
                for row in 0 ... 6 {
                    let point = HorizonPoint(
                        x: region.minX + (region.maxX - region.minX) * Double(column) / 12,
                        y: region.minY + (region.maxY - region.minY) * Double(row) / 6
                    )
                    if frame.sunWeight >= 0.01 {
                        let distance = hypot(
                            (point.x - frame.sun.x) * canvas.aspect, point.y - frame.sun.y
                        )
                        if distance <= HorizonGeometry.sunRadius + 2 / canvas.pixelHeight {
                            continue
                        }
                    }
                    let color = HorizonField.color(
                        at: point, canvas: canvas, frame: frame,
                        bands: HorizonField.Bands(phase: phase, edgeWidth: 0),
                        palette: palette, hush: hush
                    )
                    least = min(least, HorizonLegibility.contrast(HorizonLegibility.ink, color))
                }
            }
        }
        return least
    }
}
