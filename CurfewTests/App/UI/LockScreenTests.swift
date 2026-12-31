import AppKit
@testable import Curfew
import CurfewAtmosphere
@testable import CurfewKit
import Foundation
import SwiftUI
import Testing

/// The lock's words, the arrival and leaving timeline, the override composer
/// and the evening close-out, as pure values.
struct LockClockTextTests {
    @Test("LockClockText respects locale day-period placement")
    func clockPeriodPlacement() {
        let sample = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let usParts = LockClockText.parts(sample, locale: Locale(identifier: "en_US"))
        #expect(usParts.count == 2)
        #expect(usParts.first?.isPeriod == false)
        #expect(usParts.last?.isPeriod == true)

        let koParts = LockClockText.parts(sample, locale: Locale(identifier: "ko_KR"))
        #expect(koParts.count == 2)
        #expect(koParts.first?.isPeriod == true)
        #expect(koParts.last?.isPeriod == false)

        let zhParts = LockClockText.parts(sample, locale: Locale(identifier: "zh_TW"))
        #expect(zhParts.count == 2)
        #expect(zhParts.first?.isPeriod == true)
        #expect(zhParts.last?.isPeriod == false)

        let deParts = LockClockText.parts(sample, locale: Locale(identifier: "de_DE"))
        #expect(deParts.allSatisfy { !$0.isPeriod })

        let jaParts = LockClockText.parts(sample, locale: Locale(identifier: "ja_JP"))
        #expect(jaParts.allSatisfy { !$0.isPeriod })
    }
}

@MainActor
struct LockScreenTests {
    private let voice = VoicePack.standard
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    // MARK: Words

    @Test("Locked: That's the day, the unlock time and the lock symbol")
    func lockedContent() {
        let unlock = now.addingTimeInterval(9 * 3600)
        let content = LockScreenContent.resolve(
            status: .lockedUntil(unlock), now: now, leadMinutes: 30, voice: voice
        )
        #expect(content.headline == "That's the day.")
        #expect(content.line == voice.unlocksAt(unlock))
        #expect(content.symbol == .locked)
        #expect(!content.isLeadIn)
    }

    @Test("Inside the Sunrise lead the lock says Nearly morning and counts down")
    func leadInContent() {
        let unlock = now.addingTimeInterval(12 * 60 - 20)
        let content = LockScreenContent.resolve(
            status: .lockedUntil(unlock), now: now, leadMinutes: 30, voice: voice
        )
        #expect(content.headline == "Nearly morning.")
        #expect(content.line == "Unlocks in 12 minutes")
        #expect(content.symbol == .sunrise)
        #expect(content.isLeadIn)
        let outside = LockScreenContent.resolve(
            status: .lockedUntil(now.addingTimeInterval(31 * 60)), now: now,
            leadMinutes: 30, voice: voice
        )
        #expect(!outside.isLeadIn)
        let atUnlock = LockScreenContent.resolve(
            status: .lockedUntil(now), now: now, leadMinutes: 0, voice: voice
        )
        #expect(!atUnlock.isLeadIn)
    }

    @Test("The other states speak of this Mac, and release welcomes back")
    func otherStates() {
        let passed = LockScreenContent.resolve(
            status: .stillLocked,
            now: now,
            leadMinutes: 30,
            voice: voice
        )
        #expect(passed.line == "The unlock time has passed. This Mac is still locked.")
        let unknown = LockScreenContent.resolve(
            status: .unknown,
            now: now,
            leadMinutes: 30,
            voice: voice
        )
        #expect(unknown.line == "This Mac stays locked until the schedule lifts.")
        let released = LockScreenContent.resolve(
            status: .released,
            now: now,
            leadMinutes: 30,
            voice: voice
        )
        #expect(released.headline == "Curfew's over. Welcome back.")
        #expect(released.line == nil)
        for content in [passed, unknown, released] {
            #expect(!(content.line ?? "").contains("computer"))
        }
    }

    @Test("VoiceOver hears one clean sentence")
    func accessibilitySummary() {
        let unlock = now.addingTimeInterval(9 * 3600)
        let locked = LockScreenContent.resolve(
            status: .lockedUntil(unlock), now: now, leadMinutes: 30, voice: voice
        )
        #expect(plain(locked.accessibilitySummary).hasPrefix("This Mac is locked until "))
        #expect(locked.accessibilitySummary.filter { $0 == "." }.count == 1)
        #expect(!locked.accessibilitySummary.contains(".."))
        let lead = LockScreenContent.resolve(
            status: .lockedUntil(now.addingTimeInterval(600)), now: now, leadMinutes: 30,
            voice: voice
        )
        #expect(lead.accessibilitySummary == "This Mac unlocks in 10 minutes.")
    }

    // MARK: Override

    @Test("The composer reports progress, then cooling off, then is ready")
    func overrideComposerStates() {
        let short = OverrideComposerState(
            characters: 32,
            cooldown: 299,
            overridesRemaining: 2,
            minutes: 15
        )
        #expect(short.progress == "32 of 50 characters")
        #expect(short.coolingOff == "You can unlock in 4:59")
        #expect(!short.canHold)
        let cooling = OverrideComposerState(
            characters: 60,
            cooldown: 10,
            overridesRemaining: 2,
            minutes: 15
        )
        #expect(cooling.progress == "50 of 50 characters")
        #expect(cooling.coolingOff == "You can unlock in 0:10")
        #expect(!cooling.canHold)
        let ready = OverrideComposerState(
            characters: 60,
            cooldown: 0,
            overridesRemaining: 2,
            minutes: 15
        )
        #expect(ready.coolingOff == nil)
        #expect(ready.canHold)
        #expect(ready.holdLabel == "Hold to unlock")
        #expect(OverrideComposerState(
            characters: 60,
            cooldown: 0,
            overridesRemaining: 0,
            minutes: 15
        ).canHold == false)
    }

    // MARK: Close-out

    @Test("The close-out asks about the one thing only when there was one")
    func closeOutQuestion() {
        var closeOut = EveningCloseOut(oneThing: "Ship the billing migration")
        #expect(closeOut.asksOneThing)
        #expect(!closeOut.canSave(hasAnswers: false))
        closeOut.oneThingDone = false
        #expect(closeOut.canSave(hasAnswers: false))
        var recorded: [Bool] = []
        closeOut.record { recorded.append($0) }
        #expect(recorded == [false])

        let none = EveningCloseOut(oneThing: nil)
        #expect(!none.asksOneThing)
        var nothing: [Bool] = []
        none.record { nothing.append($0) }
        #expect(nothing.isEmpty)
        #expect(EveningCloseOut(oneThing: "   ").asksOneThing == false)
    }

    @Test("The close-out finds the morning's one thing for the day the lock ended")
    func closeOutFindsTheDay() throws {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        let records = try [
            JournalDayRecord(
                day: #require(calendar.date(byAdding: .day, value: -1, to: day)),
                oneThing: "Old"
            ),
            JournalDayRecord(day: day, oneThing: "Ship it")
        ]
        let lock = try #require(calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day))
        #expect(EveningCloseOut
            .oneThing(in: records, forLockAt: lock, calendar: calendar) == "Ship it")
        let afterMidnight = lock.addingTimeInterval(7 * 3600)
        #expect(EveningCloseOut
            .oneThing(in: records, forLockAt: afterMidnight, calendar: calendar) == "Ship it")
    }

    // MARK: Warnings

    @Test("Warning notifications are titled by time to curfew with the stage line as body")
    func warningPayloads() throws {
        let thirty = try #require(WarningNotificationManager.payload(for: .thirtyMinutes))
        #expect(thirty.title == "30 minutes to curfew")
        #expect(thirty.body == "Start wrapping up.")
        let one = try #require(WarningNotificationManager.payload(for: .oneMinute))
        #expect(one.title == "1 minute to curfew")
        #expect(one.body == "Save now. This Mac is about to lock.")
        for stage in [
            WarningStage.thirtyMinutes,
            .fifteenMinutes,
            .fiveMinutes,
            .twoMinutes,
            .oneMinute
        ] {
            #expect(WarningNotificationManager.payload(for: stage)?.title != "Curfew")
        }
        #expect(WarningNotificationManager.snoozeActionTitle == "1 more minute")
        #expect(WarningNotificationManager.distractionPayload().title == "Still with it?")
    }

    @Test("The notice counts in minutes until the final minute, then in seconds")
    func noticeCountdown() {
        #expect(WarningNoticeContent.countdown(secondsRemaining: 1800) == "30 min")
        #expect(WarningNoticeContent.countdown(secondsRemaining: 299) == "5 min")
        #expect(WarningNoticeContent.countdown(secondsRemaining: 61) == "2 min")
        #expect(WarningNoticeContent.countdown(secondsRemaining: 60) == "1:00")
        #expect(WarningNoticeContent.countdown(secondsRemaining: 42) == "0:42")
        #expect(WarningNoticeContent.countdown(secondsRemaining: -4) == "0:00")
        #expect(WarningNoticeContent
            .spokenCountdown(secondsRemaining: 100) == "2 minutes to curfew")
    }

    @Test("The countdown reads as time left, in one plain word")
    func noticeCountdownLabel() {
        #expect(WarningNoticeContent.countdownLabel == "left")
    }

    @Test("Dusk gathers over the last five minutes without a single jump")
    func duskIsContinuous() {
        #expect(WarningDusk.progress(secondsRemaining: 1800) == 0)
        #expect(WarningDusk.progress(secondsRemaining: 300) == 0)
        #expect(WarningDusk.progress(secondsRemaining: 0) == 1)
        #expect(WarningDusk.progress(secondsRemaining: -5) == 1)
        var previous = WarningDusk.progress(secondsRemaining: 301)
        for second in stride(from: 300, through: 0, by: -1) {
            let progress = WarningDusk.progress(secondsRemaining: TimeInterval(second))
            #expect(progress >= previous)
            #expect(progress - previous < 0.01, "jumped at \(second)s")
            previous = progress
        }
    }

    @Test("The notice deepens from dusk into the lock's night, darker every step")
    func noticeDeepensIntoNight() {
        let palette = HorizonPalette.standard
        let environment = EnvironmentValues()
        func rgb(_ color: Color) -> [Float] {
            let resolved = color.resolve(in: environment)
            return [resolved.red, resolved.green, resolved.blue]
        }
        func close(_ lhs: [Float], _ rhs: [Float]) -> Bool {
            zip(lhs, rhs).allSatisfy { abs($0 - $1) < 0.02 }
        }
        func luminance(_ dusk: Double) -> Float {
            let color = rgb(WarningNoticeView.panelFill(dusk: dusk, palette: palette))
            return 0.2126 * color[0] + 0.7152 * color[1] + 0.0722 * color[2]
        }
        let plum = palette.dusk[2]
        let start = [Float(plum.red), Float(plum.green), Float(plum.blue)]
        let night = rgb(HorizonGlassLook.solidFill(palette))
        #expect(close(rgb(WarningNoticeView.panelFill(dusk: 0, palette: palette)), start))
        #expect(close(rgb(WarningNoticeView.panelFill(dusk: 1, palette: palette)), night))
        let steps = stride(from: 0.0, through: 1.0, by: 0.05).map(luminance)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $1 <= $0 })
    }

    @Test("Early notices can be dismissed; the last five minutes stay")
    func noticeVisibility() {
        var visibility = WarningNoticeVisibility()
        #expect(visibility.shouldShow(.thirtyMinutes))
        visibility.dismiss(.thirtyMinutes)
        #expect(!visibility.shouldShow(.thirtyMinutes))
        #expect(visibility.shouldShow(.fifteenMinutes))
        #expect(visibility.shouldShow(.fiveMinutes))
        #expect(visibility.shouldShow(.oneMinute))
        #expect(!WarningNoticeVisibility.isDismissible(.fiveMinutes))
        #expect(WarningNoticeVisibility.isDismissible(.fifteenMinutes))
        #expect(!visibility.shouldShow(.lockout))
    }
}

extension LockScreenTests {
    @Test("Unlock line stays hidden at rest unless requested, interacting, lead-in, or uncertain")
    func unlockLineVisibilityAtRest() {
        let unlock = now.addingTimeInterval(9 * 3600)
        #expect(!LockScreenContent.showsUnlockLineAtRest(
            status: .lockedUntil(unlock),
            isLeadIn: false,
            showsUnlockTimeAtRest: false,
            isInteracting: false
        ))
        #expect(LockScreenContent.showsUnlockLineAtRest(
            status: .lockedUntil(unlock),
            isLeadIn: true,
            showsUnlockTimeAtRest: false,
            isInteracting: false
        ))
        #expect(LockScreenContent.showsUnlockLineAtRest(
            status: .lockedUntil(unlock),
            isLeadIn: false,
            showsUnlockTimeAtRest: true,
            isInteracting: false
        ))
        #expect(LockScreenContent.showsUnlockLineAtRest(
            status: .lockedUntil(unlock),
            isLeadIn: false,
            showsUnlockTimeAtRest: false,
            isInteracting: true
        ))
        #expect(LockScreenContent.showsUnlockLineAtRest(
            status: .stillLocked,
            isLeadIn: false,
            showsUnlockTimeAtRest: false,
            isInteracting: false
        ))
        #expect(LockScreenContent.showsUnlockLineAtRest(
            status: .unknown,
            isLeadIn: false,
            showsUnlockTimeAtRest: false,
            isInteracting: false
        ))
    }
}
