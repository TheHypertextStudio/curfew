@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct SetupSchedulePatternTests {
    private let base = SetupScheduleDraft(
        lockMinutes: 22 * 60, unlockMinutes: 7 * 60, workingDays: [.monday, .tuesday]
    )

    @Test("Every night locks all seven nights at one time")
    func everyNight() {
        let schedule = base.with(pattern: .everyNight).schedule(basedOn: .standardNineToFive)
        for day in Weekday.allCases {
            #expect(!schedule.rule(for: day).isDayOff)
            #expect(schedule.rule(for: day).lockMinutes == 22 * 60)
        }
    }

    @Test("Later on weekends gives Friday and Saturday nights their own times, an hour later")
    func weekends() {
        var draft = base.with(pattern: .weekendsDiffer)
        #expect(draft.weekendLock == 23 * 60)
        #expect(draft.weekendUnlock == 8 * 60)
        draft = draft.adjusting(.weekendCurfew, by: 30)
        let schedule = draft.schedule(basedOn: .standardNineToFive)
        #expect(schedule.rule(for: .friday).lockMinutes == 23 * 60 + 30)
        #expect(schedule.rule(for: .saturday).unlockMinutes == 8 * 60)
        #expect(schedule.rule(for: .sunday).lockMinutes == 22 * 60)
        #expect(schedule.rule(for: .thursday).unlockMinutes == 7 * 60)
        #expect(Weekday.allCases.allSatisfy { !schedule.rule(for: $0).isDayOff })
    }

    @Test("Picked nights leave the rest off, and need at least one")
    func picked() {
        let schedule = base.schedule(basedOn: .standardNineToFive)
        #expect(!schedule.rule(for: .monday).isDayOff)
        #expect(schedule.rule(for: .friday).isDayOff)
        var none = base
        none.workingDays = []
        #expect(!none.hasNights)
        #expect(none.with(pattern: .everyNight).hasNights)
    }

    @Test("A curfew at or after midnight ends that night, not the start of the same day")
    func midnightCurfewEndsTheNight() throws {
        var draft = base.with(pattern: .weekendsDiffer)
        draft.weekendLockMinutes = 0
        draft.weekendUnlockMinutes = 8 * 60
        let schedule = draft.schedule(basedOn: .standardNineToFive)
        #expect(schedule.rule(for: .friday).lockMinutes == 24 * 60)
        #expect(schedule.rule(for: .sunday).lockMinutes == 22 * 60)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // Friday 18 December 2026, 8:14 PM: still four hours before curfew.
        let fridayEvening = try #require(calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: 20, minute: 14)
        ))
        let window = try #require(schedule.scheduleWindow(for: fridayEvening, calendar: calendar))
        #expect(window.lockDate > fridayEvening)
        #expect(calendar.component(.day, from: window.lockDate) == 19)

        let next = try #require(
            CurfewAppModel.nextCurfew(in: schedule, after: fridayEvening, calendar: calendar)
        )
        #expect(next.lock == window.lockDate)
        #expect(minutesToHHMM(schedule.rule(for: .friday).lockMinutes) == "00:00")

        let read = SetupScheduleDraft.prefilled(from: schedule)
        #expect(read.weekendLock == 0)
    }

    @Test("A schedule reads back as the pattern it was made with")
    func prefill() {
        let weekend = base.with(pattern: .weekendsDiffer).schedule(basedOn: .standardNineToFive)
        let read = SetupScheduleDraft.prefilled(from: weekend)
        #expect(read.pattern == .weekendsDiffer)
        #expect(read.lockMinutes == 22 * 60)
        #expect(read.weekendLock == 23 * 60)
        let nightly = base.with(pattern: .everyNight).schedule(basedOn: .standardNineToFive)
        #expect(SetupScheduleDraft.prefilled(from: nightly).pattern == .everyNight)
        #expect(SetupScheduleDraft.prefilled(from: base.schedule(basedOn: .standardNineToFive))
            .pattern
            == .pickNights)
    }

    @Test("Weekend times can't cross each other either")
    func weekendBounds() {
        let draft = SetupScheduleDraft(
            lockMinutes: 22 * 60, unlockMinutes: 7 * 60, workingDays: Set(Weekday.allCases),
            pattern: .weekendsDiffer, weekendLockMinutes: 8 * 60, weekendUnlockMinutes: 7 * 60
        )
        #expect(draft.adjusting(.weekendCurfew, by: -15) == draft)
    }
}

struct SetupPresetTests {
    @Test("The first preset of each set is the factory default, so a fresh install matches it")
    func defaultsMatch() {
        let config = ReflectionConfiguration.default
        #expect(ReflectionPreset.matching(
            config.eveningPrompts, enabled: true, in: ReflectionPreset.evening
        )?.id == "wrap-up")
        #expect(ReflectionPreset.matching(
            config.morningPrompts, enabled: true, in: ReflectionPreset.morning
        )?.id == "one-thing-ready")
        #expect(WarningPreset.matching(.default)?.id == "half-hour")
    }

    @Test("Choosing a preset writes its questions, and None turns them off")
    func applying() throws {
        let work = try #require(ReflectionPreset.evening.first { $0.id == "work" })
        let applied = work.applied(to: .default, gate: .evening)
        #expect(applied.eveningPrompts.count == 4)
        #expect(applied.eveningEnabled)
        #expect(applied.morningPrompts == ReflectionConfiguration.default.morningPrompts)
        let none = try #require(ReflectionPreset.evening.last)
        let off = none.applied(to: applied, gate: .evening)
        #expect(!off.eveningEnabled)
        #expect(ReflectionPreset.matching(
            off.eveningPrompts, enabled: false, in: ReflectionPreset.evening
        )?.id == "off")
    }

    @Test("Every morning set keeps today's one thing, which Today and the Journal read")
    func morningKeepsOneThing() {
        let oneThing = ReflectionDefaults.morningPrompts[0].id
        for preset in ReflectionPreset.morning {
            if let prompts = preset.prompts {
                #expect(prompts.first?.id == oneThing, "\(preset.label)")
            }
        }
    }

    @Test("The evening sets that ask what to continue keep its identity for Sunrise's note")
    func eveningKeepsNote() {
        for id in ["wrap-up", "quick", "work"] {
            let preset = ReflectionPreset.evening.first { $0.id == id }
            #expect(preset?.prompts?
                .contains { $0.id == ReflectionDefaults.leftForNextTimePromptID }
                == true)
        }
    }

    @Test("Warning presets stay in order and are already normalized")
    func warnings() {
        for preset in WarningPreset.all {
            #expect(preset.intervals == preset.intervals.normalized)
            let minutes = WarningPreset.minutes(preset.intervals)
            #expect(minutes == minutes.sorted(by: >))
        }
        #expect(GettingStartedCopy.warningsLine(.default, locale: Locale(identifier: "en_US"))
            == "Warnings at 30, 15, 5, 2, and 1 minutes before curfew.")
        #expect(GettingStartedCopy.warningsLine(.default, locale: Locale(identifier: "en_GB"))
            == "Warnings at 30, 15, 5, 2 and 1 minutes before curfew.")
    }
}

struct GettingStartedCopyTests {
    @Test("The welcome says what Curfew is in one sentence and three captions")
    func welcome() {
        #expect(GettingStartedCopy.welcomeLine
            == "At the time you pick, this Mac locks until morning.")
        #expect(GettingStartedCopy.introCaptions == [
            "You work.", "At curfew, this Mac locks.", "In the morning it opens again."
        ])
        #expect(GettingStartedCopy.begin == "Get started")
    }

    @Test("The permission screen asks for Accessibility alone, with one line saying why")
    func permissionLine() {
        #expect(GettingStartedCopy.accessibilityLine
            == "Allow Accessibility, so shortcuts can't dismiss the lock.")
    }

    @Test("The account screen offers this Mac only and a license key")
    func account() {
        #expect(GettingStartedCopy.signIn == "Sign in")
        #expect(GettingStartedCopy.useLocally == "Use on this Mac only")
        #expect(GettingStartedCopy.haveLicenseKey == "I have a license key")
    }

    @Test("The account screen lists what signing in adds without overpromising phone controls")
    func accountLines() {
        #expect(GettingStartedCopy.accountLines.map(\.text) == [
            "Your schedule and questions on every device.",
            "Lock this Mac from your phone.",
            "Or keep everything on this Mac."
        ])
    }

    @Test("Step 3 states tonight's actual curfew time")
    func readyLineTonight() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 16, hour: 10
        )))
        let curfew = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 16, hour: 18
        )))
        let time = curfew.formatted(date: .omitted, time: .shortened)
        #expect(GettingStartedCopy.readyLine(curfew: curfew, now: now, calendar: calendar)
            == "Curfew locks tonight at \(time).")
    }

    @Test("Step 3 names the day when curfew is not tonight")
    func readyLineOtherDays() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 16, hour: 20
        )))
        let tomorrow = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 17, hour: 18
        )))
        let later = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 19, hour: 18
        )))
        let time = tomorrow.formatted(date: .omitted, time: .shortened)
        let weekday = later.formatted(.dateTime.weekday(.wide))
        #expect(GettingStartedCopy.readyLine(curfew: tomorrow, now: now, calendar: calendar)
            == "Curfew locks tomorrow at \(time).")
        #expect(GettingStartedCopy.readyLine(curfew: later, now: now, calendar: calendar)
            == "Curfew locks \(weekday) at \(time).")
        #expect(GettingStartedCopy.readyLine(curfew: nil, now: now, calendar: calendar)
            == "No curfew is set.")
    }

    @Test("Setup copy follows the launch words")
    func wordsTable() {
        let lines = GettingStartedCopy.introCaptions + [
            GettingStartedCopy.welcomeTitle,
            GettingStartedCopy.welcomeLine,
            GettingStartedCopy.scheduleTitle,
            GettingStartedCopy.sunriseTitle,
            GettingStartedCopy.reflectionTitle,
            GettingStartedCopy.accountLine,
            GettingStartedCopy.accountFailed,
            GettingStartedCopy.useLocallyHint,
            GettingStartedCopy.docketLine,
            GettingStartedCopy.calendarLine,
            GettingStartedCopy.openAtLoginLine,
            GettingStartedCopy.menuBarIconLine,
            GettingStartedCopy.accessibilityLine,
            GettingStartedCopy.notificationsAsk,
            GettingStartedCopy.helperAsk,
            GettingStartedCopy.noScheduleYet,
            GettingStartedCopy.accessibilityReason,
            GettingStartedCopy.notificationsReason,
            GettingStartedCopy.helperReason,
            GettingStartedCopy.helperAbsentNote,
            GettingStartedCopy.dragInstruction,
            GettingStartedCopy.immediateLockTitle,
            GettingStartedCopy.immediateLockMessage
        ] + GettingStartedCopy.pitchLines.map(\.text)
        for line in lines {
            let lowered = line.lowercased()
            for banned in [
                "lockout",
                "daemon",
                "background protection",
                "computer",
                "device",
                "!"
            ] {
                #expect(!lowered.contains(banned), "\(line) uses \(banned)")
            }
            #expect(!line.contains(" — "), "\(line) uses a dash as punctuation")
        }
        #expect(GettingStartedCopy.helperReason.contains("Curfew helper") ||
            GettingStartedCopy.helperTitle == "Curfew helper")
        #expect(GettingStartedCopy.helperAbsentNote.contains("the Curfew helper"))
        #expect(GettingStartedCopy.immediateLockTitle == "This Mac locks right away")
    }
}
