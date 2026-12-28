@testable import Curfew
import CurfewAtmosphere
import CurfewKit
import Foundation
import Testing

struct CurfewWidgetPresentationTests {
    private let clock: (Date) -> String = { _ in "6:00 PM" }

    @Test("Before curfew the widget shows hours and minutes and the curfew time")
    func working() {
        let now = Date()
        let lock = now.addingTimeInterval(150 * 60)
        let presentation = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 150, lockDate: lock, unlockDate: nil,
            countdownRange: now ..< lock, timeFormatter: clock
        )
        #expect(presentation.headline == "2:30")
        #expect(presentation.headlineIsCountdown)
        #expect(presentation.liveCountdownRange == now ... lock)
        #expect(presentation.line == "until curfew at 6:00 PM")
        #expect(presentation.accessibilityLabel == "2 hours 30 minutes until curfew at 6:00 PM.")
    }

    @Test("Live countdown range is cleared for paused, locked, released, and day off faces")
    func liveCountdownRangeGating() {
        let now = Date()
        let lock = now.addingTimeInterval(600)
        let paused = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 10, lockDate: lock, unlockDate: nil,
            countdownRange: now ..< lock, isCountdownPaused: true
        )
        #expect(paused.liveCountdownRange == nil)
        let locked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: lock,
            countdownRange: now ..< lock
        )
        #expect(locked.liveCountdownRange == nil)
        let released = CurfewWidgetPresentation(
            phase: "released", minutesRemaining: 0, lockDate: nil, unlockDate: lock,
            countdownRange: now ..< lock
        )
        #expect(released.liveCountdownRange == nil)
        let dayOff = CurfewWidgetPresentation(
            phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil,
            countdownRange: now ..< lock
        )
        #expect(dayOff.liveCountdownRange == nil)
    }

    @Test("The sun sits lower as curfew nears")
    func sunLowers() {
        func height(_ minutes: Int) -> Double? {
            CurfewWidgetPresentation(
                phase: "warning", minutesRemaining: minutes, lockDate: nil, unlockDate: nil
            ).sunHeight
        }
        #expect(height(600) == 1)
        #expect((height(240) ?? 0) > (height(30) ?? 1))
        #expect(height(0) == 0)
    }

    @Test("While locked there is no sun and the line names the unlock time")
    func locked() {
        let presentation = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: Date(),
            timeFormatter: { _ in "7:00 AM" }
        )
        #expect(presentation.sunHeight == nil)
        #expect(presentation.line == "Unlocks at 7:00 AM")
        #expect(!presentation.headlineIsCountdown)
    }

    @Test("Countdown matches the app's H:MM format")
    func countdownFormat() {
        #expect(CurfewWidgetPresentation.countdown(minutes: 5) == "0:05")
        #expect(CurfewWidgetPresentation.countdown(minutes: 61) == "1:01")
        #expect(CurfewWidgetPresentation.countdown(minutes: -3) == "0:00")
    }

    @Test("While released past curfew the widget shows Unlocked and names when it ends")
    func released() {
        let presentation = CurfewWidgetPresentation(
            phase: "released", minutesRemaining: 0, lockDate: nil, unlockDate: Date(),
            timeFormatter: { _ in "7:00 AM" }
        )
        #expect(presentation.headline == "Unlocked")
        #expect(!presentation.headlineIsCountdown)
        #expect(presentation.line == "Until 7:00 AM")
        #expect(presentation.sunHeight == 1)
        #expect(presentation.accessibilityLabel == "Unlocked. Until 7:00 AM.")
    }

    @Test("Control Center presentation maps every phase and gates live countdowns")
    func controlPresentation() {
        let now = Date()
        let lock = now.addingTimeInterval(95 * 60)
        let working = CurfewControlPresentation(
            phase: "working", minutesRemaining: 95, countdownRange: now ..< lock,
            isCountdownPaused: false
        )
        #expect(working.label == "1:35")
        #expect(working.symbolName == "sun.horizon")
        #expect(working.liveCountdownRange == now ... lock)

        let paused = CurfewControlPresentation(
            phase: "warning", minutesRemaining: 12, countdownRange: now ..< lock,
            isCountdownPaused: true
        )
        #expect(paused.label == "0:12")
        #expect(paused.liveCountdownRange == nil)

        let locked = CurfewControlPresentation(
            phase: "locked", minutesRemaining: 0, countdownRange: nil,
            isCountdownPaused: false
        )
        #expect(locked.label == "Locked")
        #expect(locked.symbolName == "lock.fill")
        #expect(locked.liveCountdownRange == nil)

        let released = CurfewControlPresentation(
            phase: "released", minutesRemaining: 0, countdownRange: nil,
            isCountdownPaused: false
        )
        #expect(released.label == "Unlocked")
        #expect(released.symbolName == "lock.open")
        #expect(released.liveCountdownRange == nil)

        let dayOff = CurfewControlPresentation(
            phase: "day_off", minutesRemaining: 0, countdownRange: nil,
            isCountdownPaused: false
        )
        #expect(dayOff.label == "Day off")
        #expect(dayOff.symbolName == "sun.max")
        #expect(dayOff.liveCountdownRange == nil)
    }

    @Test("Widget words avoid internal terms")
    func vocabulary() {
        for phase in ["working", "warning", "locked", "day_off", "released"] {
            let presentation = CurfewWidgetPresentation(
                phase: phase, minutesRemaining: 30, lockDate: Date(), unlockDate: Date()
            )
            for text in [
                presentation.headline,
                presentation.line,
                presentation.accessibilityLabel
            ] {
                for banned in ["enforcement", "Warning", "T-", "streak", "lockout"] {
                    #expect(!text.contains(banned), "\(text)")
                }
            }
        }
    }

    @Test("Sky mood and status symbol map daytime and warning phases")
    func dayAndWarningSkyMoods() {
        let highWork = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 408, lockDate: Date(), unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        #expect(highWork.skyMood.elevation > 0.35)
        #expect(!highWork.skyMood.isNight)
        #expect(highWork.statusSymbol == "sunset")

        let lowWork = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 58, lockDate: Date(), unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        #expect((0.05 ..< 0.25).contains(lowWork.skyMood.elevation))
        #expect(lowWork.skyMood.bodyYFraction > highWork.skyMood.bodyYFraction)
        #expect(!lowWork.skyMood.isNight)

        let warning = CurfewWidgetPresentation(
            phase: "warning", minutesRemaining: 10, lockDate: Date(), unlockDate: nil,
            dayMinutes: 480, timeFormatter: clock
        )
        #expect((-0.05 ... 0.08).contains(warning.skyMood.elevation))
        #expect(!warning.skyMood.isNight)
        #expect(warning.statusSymbol == "sunset")
    }

    @Test("Sky mood and status symbol map locked, released, day off, and paused phases")
    func nightReleaseAndPausedSkyMoods() {
        let locked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: Date(),
            timeFormatter: clock
        )
        #expect(locked.skyMood.elevation < -0.5)
        #expect(locked.skyMood.isNight)
        #expect(locked.skyMood.showsStars)
        #expect(locked.statusSymbol == "sunrise")

        let lockedNoUnlock = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: nil
        )
        #expect(lockedNoUnlock.statusSymbol == "moon.stars")

        let released = CurfewWidgetPresentation(
            phase: "released", minutesRemaining: 0, lockDate: nil, unlockDate: Date(),
            timeFormatter: clock
        )
        #expect((0.02 ... 0.10).contains(released.skyMood.elevation))
        #expect(!released.skyMood.isNight)
        #expect(released.statusSymbol == "lock.open")

        let dayOff = CurfewWidgetPresentation(
            phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil
        )
        #expect(dayOff.skyMood.elevation >= 0.65)
        #expect(!dayOff.skyMood.isNight)
        #expect(dayOff.statusSymbol == "sun.max")

        let paused = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 120, lockDate: Date(), unlockDate: nil,
            isCountdownPaused: true, timeFormatter: clock
        )
        #expect(paused.isPaused)
        #expect(paused.skyMood.isPaused)
        #expect(paused.statusSymbol == "pause.circle")
    }

    @Test("Warm white text stays legible across all palettes and sky moods")
    func paletteContrastGuarantees() {
        let warmWhite = HorizonRGB(0.99, 0.97, 0.94)
        let moods: [(String, CurfewWidgetSkyMood)] = [
            (
                "working-high",
                CurfewWidgetSkyMood(phase: .working, sunHeight: 0.85, isPaused: false)
            ),
            ("working-low", CurfewWidgetSkyMood(phase: .working, sunHeight: 0.12, isPaused: false)),
            ("warning", CurfewWidgetSkyMood(phase: .warning, sunHeight: 0.02, isPaused: false)),
            ("locked", CurfewWidgetSkyMood(phase: .locked, sunHeight: nil, isPaused: false)),
            ("released", CurfewWidgetSkyMood(phase: .released, sunHeight: 1, isPaused: false)),
            ("day-off", CurfewWidgetSkyMood(phase: .dayOff, sunHeight: 1, isPaused: false))
        ]
        for choice in RestAppearancePreferences.Palette.allCases {
            let palette = HorizonPalette(choice)
            for (name, mood) in moods {
                let groundRatio = Self.contrast(
                    warmWhite,
                    palette.ground(elevation: mood.elevation)
                )
                let skyRatio = Self.contrast(warmWhite, palette.ramp(0, elevation: mood.elevation))
                #expect(
                    groundRatio >= 7.0,
                    "\(choice.rawValue)/\(name) ground contrast \(groundRatio) < 7.0"
                )
                #expect(
                    skyRatio >= 4.5,
                    "\(choice.rawValue)/\(name) far-sky contrast \(skyRatio) < 4.5"
                )
            }
        }
    }

    private static func contrast(_ first: HorizonRGB, _ second: HorizonRGB) -> Double {
        let one = luminance(first)
        let two = luminance(second)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    private static func luminance(_ color: HorizonRGB) -> Double {
        func channel(_ value: Double) -> Double {
            let clamped = min(max(value, 0), 1)
            return clamped <= 0.04045 ? clamped / 12.92 : pow((clamped + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.red) + 0.7152 * channel(color.green)
            + 0.0722 * channel(color.blue)
    }
}
