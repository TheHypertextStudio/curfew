@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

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
        #expect(WarningPreset.minutes(.default) == [30, 15, 5, 2, 1])
    }
}

struct GettingStartedCopyTests {
    @Test("The permission screen asks for Accessibility alone, with one line saying why")
    func permissionLine() {
        #expect(GettingStartedCopy.accessibilityLine
            == "Allow Accessibility so shortcuts can't dismiss the lock.")
    }

    @Test("The account screen offers this Mac only and a license key")
    func account() {
        #expect(GettingStartedCopy.signIn == "Sign in")
        #expect(GettingStartedCopy.useLocally == "This Mac only")
        #expect(GettingStartedCopy.haveLicenseKey == "Enter license key")
    }

    @Test("The last screen states when this Mac locks tonight")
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
            == "This Mac locks tonight at \(time).")
    }

    @Test("The last screen names the day when curfew is not tonight")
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
            == "This Mac locks tomorrow at \(time).")
        #expect(GettingStartedCopy.readyLine(curfew: later, now: now, calendar: calendar)
            == "This Mac locks \(weekday) at \(time).")
        #expect(GettingStartedCopy.readyLine(curfew: nil, now: now, calendar: calendar)
            == "No curfew is set.")
    }

    @Test("Buttons in setup are three words or fewer")
    func buttonsAreShort() {
        let buttons = [
            GettingStartedCopy.next,
            GettingStartedCopy.done,
            GettingStartedCopy.skip,
            GettingStartedCopy.signIn,
            GettingStartedCopy.useLocally,
            GettingStartedCopy.haveLicenseKey,
            GettingStartedCopy.useSchedule,
            GettingStartedCopy.noScheduleYet,
            GettingStartedCopy.openSystemSettings,
            GettingStartedCopy.installHelper
        ]
        for button in buttons {
            #expect(button.split(separator: " ").count <= 3, "\(button) is too long")
        }
    }

    @Test("Setup copy follows the launch words")
    func wordsTable() {
        let lines = [
            GettingStartedCopy.accountLine,
            GettingStartedCopy.accountFailed,
            GettingStartedCopy.useLocallyHint,
            GettingStartedCopy.docketAsk,
            GettingStartedCopy.calendarAsk,
            GettingStartedCopy.openAtLogin,
            GettingStartedCopy.menuBarIcon,
            GettingStartedCopy.accessibilityLine,
            GettingStartedCopy.notificationsAsk,
            GettingStartedCopy.helperAsk,
            GettingStartedCopy.noScheduleYet,
            GettingStartedCopy.notificationsReason,
            GettingStartedCopy.helperReason,
            GettingStartedCopy.helperAbsentNote,
            GettingStartedCopy.dragInstruction,
            GettingStartedCopy.immediateLockTitle,
            GettingStartedCopy.immediateLockMessage
        ] + FirstRunStep.allCases.map(\.title)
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
        #expect(GettingStartedCopy.helperAbsentNote.contains("the Curfew helper"))
        #expect(GettingStartedCopy.immediateLockTitle == "This Mac locks right away")
    }
}
