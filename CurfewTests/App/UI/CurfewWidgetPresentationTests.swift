@testable import Curfew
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
            countdownRange: now ..< lock, locale: Locale(identifier: "en_US"),
            timeFormatter: clock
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
        #expect(presentation.headline == "Still up, are we?")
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

    @Test("Widget presentation and spoken duration format cleanly across locales")
    func multiLocaleSmokeTest() {
        let now = Date(timeIntervalSince1970: 1_763_316_000)
        let lock = now.addingTimeInterval(150 * 60)
        let locales = ["en_US", "en_GB", "de_DE", "ja_JP", "ar_SA"].map(Locale.init(identifier:))
        for locale in locales {
            let presentation = CurfewWidgetPresentation(
                phase: "working",
                minutesRemaining: 150,
                lockDate: lock,
                unlockDate: nil,
                countdownRange: now ..< lock,
                locale: locale
            )
            #expect(!presentation.headline.isEmpty)
            #expect(!presentation.line.isEmpty)
            #expect(!presentation.accessibilityLabel.isEmpty)
            let spoken = CurfewWidgetPresentation.spokenDuration(minutes: 150, locale: locale)
            if locale.identifier == "de_DE" || locale.identifier == "ja_JP" || locale
                .identifier == "ar_SA" {
                #expect(
                    !spoken.contains("hours"),
                    "Expected localized duration for \(locale.identifier), got \(spoken)"
                )
            }
        }
    }

    @Test("Voice packs and custom locked headline shape widget copy safely")
    func voicePacksAndCustomLockedHeadline() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = now.addingTimeInterval(12 * 60)
        let unlock = now.addingTimeInterval(8 * 3600)
        let formatTime: (Date) -> String = { _ in "6:00 PM" }

        let gentleWarning = CurfewWidgetPresentation(
            phase: "warning", minutesRemaining: 12, lockDate: lock, unlockDate: unlock,
            voice: .gentle, timeFormatter: formatTime
        )
        #expect(gentleWarning.line == "Wind down by 6:00 PM")

        let gentleLocked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: unlock,
            voice: .gentle, timeFormatter: { _ in "7:00 AM" }
        )
        #expect(gentleLocked.headline == "Rest well")
        #expect(gentleLocked.line == "Back at 7:00 AM")

        let playfulReleased = CurfewWidgetPresentation(
            phase: "released", minutesRemaining: 0, lockDate: nil, unlockDate: unlock,
            voice: .playful, timeFormatter: { _ in "7:00 AM" }
        )
        #expect(playfulReleased.headline == "One more")
        #expect(playfulReleased.line == "Until 7:00 AM sharp.")

        let minimalActive = CurfewWidgetPresentation(
            phase: "working", minutesRemaining: 120, lockDate: lock, unlockDate: unlock,
            voice: .minimal, timeFormatter: formatTime
        )
        #expect(minimalActive.line == "6:00 PM")

        let minimalDayOff = CurfewWidgetPresentation(
            phase: "day_off", minutesRemaining: 0, lockDate: nil, unlockDate: nil,
            voice: .minimal, timeFormatter: formatTime
        )
        #expect(minimalDayOff.headline == "Off")
        #expect(minimalDayOff.line == "—")

        let customLocked = CurfewWidgetPresentation(
            phase: "locked", minutesRemaining: 0, lockDate: nil, unlockDate: unlock,
            voice: .gentle, customLockedHeadline: "  Close the lid  ",
            timeFormatter: { _ in "7:00 AM" }
        )
        #expect(customLocked.headline == "Close the lid")
    }

    @Test("Every widget voice avoids internal terms across all phases")
    func voicePackVocabulary() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lock = now.addingTimeInterval(12 * 60)
        let unlock = now.addingTimeInterval(8 * 3600)
        let formatTime: (Date) -> String = { _ in "6:00 PM" }
        for choice in CurfewWidgetVoiceChoice.allCases {
            for phase in ["working", "warning", "locked", "released", "day_off"] {
                let presentation = CurfewWidgetPresentation(
                    phase: phase, minutesRemaining: 12, lockDate: lock, unlockDate: unlock,
                    voice: choice.resolved(appVoice: .standard), timeFormatter: formatTime
                )
                for text in [
                    presentation.headline, presentation.line, presentation.accessibilityLabel
                ] {
                    for banned in ["enforcement", "Warning", "T-", "streak", "lockout"] {
                        #expect(!text.contains(banned), "\(choice)/\(phase): \(text)")
                    }
                }
            }
        }
    }
}

/// Separate suite testing the Large widget's seven-day rhythm mapping and summary copy.
struct CurfewWidgetWeekRhythmTests {
    @Test("Week rhythm builder maps seven days into calm outcomes and summary copy")
    func weekRhythmBuilderSummary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2 // Monday
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        let wed = calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 9, hour: 15, minute: 0
        )) ?? Date()
        let mon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7)) ?? wed
        let tue = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8)) ?? wed
        let schedule = WeeklySchedule(rules: Dictionary(
            uniqueKeysWithValues: Weekday.allCases.map { day in
                (day, DayRule(
                    isDayOff: day == .saturday || day == .sunday,
                    lockMinutes: 18 * 60,
                    unlockMinutes: 7 * 60
                ))
            }
        ))
        let records = [
            JournalDayRecord(
                day: mon,
                ending: DayEnding(
                    cause: .calledItADay,
                    stoppedAt: mon.addingTimeInterval(17 * 3600 + 55 * 60),
                    scheduledCurfew: mon.addingTimeInterval(18 * 3600)
                )
            ),
            JournalDayRecord(day: tue, extensionMinutes: 15)
        ]
        let rhythm = WidgetWeekRhythmBuilder.build(
            now: wed,
            records: records,
            schedule: schedule,
            todayProgress: 0.72,
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        #expect(rhythm.count == 7)
        #expect(rhythm[0].outcome == .respected)
        #expect(rhythm[1].outcome == .extended)
        #expect(rhythm[2].outcome == .today)
        #expect(rhythm[3].outcome == .upcoming)
        #expect(rhythm[5].outcome == .dayOff)
        #expect(rhythm[6].outcome == .dayOff)

        let summary = WidgetDayRhythm.summaryLine(for: rhythm, locale: Locale(identifier: "en_US"))
        #expect(summary == "1 of 2 evenings respected")
        for banned in ["enforcement", "Warning", "T-", "streak", "lockout"] {
            #expect(!summary.contains(banned))
        }
    }
}
