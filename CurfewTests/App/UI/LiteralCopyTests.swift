@testable import Curfew
import CurfewKit
import Foundation
import Testing

@MainActor
struct LiteralCopyTests {
    @Test("The lock's headline is a statement, not a status report")
    func lockHeadline() {
        #expect(EncouragementMessageCatalog.messages == ["That's the day."])
    }

    @Test("Off Today says once that Curfew is off and offers one way to turn it on")
    func offTodayCopy() {
        let off = TodayPresentation.resolve(TodaySituation(
            setupComplete: true, enforcing: false, phase: .working, warningStage: .none,
            minutesRemaining: 90, upcomingCurfew: Date().addingTimeInterval(5400),
            unlockDate: nil, overrideEnds: nil, canRequestExtension: false,
            extensionsRemaining: 2, canCallItADay: false
        ))
        #expect(off.headline == .statement("Curfew is off."))
        // "Curfew is off." and "Turn on Curfew" already say it; no line
        // explains what off means.
        #expect(off.line == nil)
        #expect(off.offersTurnOn)
        #expect(off.moreTime == nil)
        #expect(!off.callsItADay)
        #expect(VoicePack.standard.turnOn == "Turn on Curfew")
    }

    @Test("Presence reminder instructions distinguish idle detection from the extra delay")
    func presenceReminderExplainsBothIntervals() {
        let idleMinutes = Int(IdleWatcher.defaultIdleThresholdSeconds) / 60
        #expect(SettingsPresencePanel.presenceNudgeNote.contains(
            "Curfew detects inactivity after \(idleMinutes) minutes without keyboard or pointer input."
        ))
        #expect(SettingsPresencePanel.presenceNudgeNote.contains(
            "The additional delay starts when the camera detects a person "
                + "and Curfew detects inactivity."
        ))
    }

    @Test("Local assistant consent states readable data and lockout limits before the switch")
    func localAssistantSummaryNamesDataAndLimits() {
        #expect(SettingsIntegrationCopy.localAIExplanation ==
            "While enabled, local assistants can read your Curfew status, schedule, activity, "
            + "and reflection text. They can't end the lock or turn off Curfew.")
    }

    @Test("Presence introduction explains the camera and its limit in two sentences")
    func presenceIntroductionNamesTheCameraLimit() {
        #expect(SettingsPresencePanel.presenceExplanation ==
            "Curfew uses the camera to estimate whether someone is at your Mac. "
            + "It cannot tell whether you're working.")
    }

    @Test("Presence copy distinguishes input inactivity from work")
    func presenceDescribesObservations() {
        #expect(SettingsPresencePanel
            .presenceDescription(.presentButIdle) == "person detected, but no recent input")
        #expect(SettingsPresencePanel
            .presenceDescription(.unknown) == "Curfew can't determine whether you're at your Mac.")
    }

    @Test("Warning copy names the time to curfew and the lock uses the screen instead of a banner")
    func notificationsDescribeLockout() throws {
        let fifteen = try #require(WarningNotificationManager.payload(for: .fifteenMinutes))
        #expect(fifteen.title == "15 minutes to curfew")
        #expect(fifteen.body == "Finish what you're in. Don't start anything new.")
        #expect(WarningNotificationManager.payload(for: .lockout) == nil)
        #expect(WarningNotificationManager.distractionPayload().body
            ==
            "You're at this Mac but haven't touched it in a while. "
            + "Back to work, or call it a break.")
    }

    @Test("Accessibility guidance names the unavailable capability")
    func healthDescribesShortcutBlocking() {
        #expect(EnforcementHealth.degradedNoAccessibility
            .bannerTitle == "Keyboard shortcut blocking is unavailable")
        #expect(EnforcementHealth.degradedTapDown
            .bannerTitle == "Keyboard shortcut blocking was interrupted")
        #expect(EnforcementHealth.active
            .settingsStatusTitle == "Keyboard shortcut blocking is available")
        #expect(EnforcementHealth.degradedNoAccessibility.bannerDetail?
            .contains("bypass shortcuts") == true)
    }

    @Test("Setup copy describes schedules without judging the user")
    func setupDescribesActions() {
        #expect(ScheduleSurfaceCopy.weeklyScheduleSubtitle
            == "Pick when curfew starts and when this Mac unlocks.")
        #expect(ScheduleSurfaceCopy.countdownPrefix == "until curfew at")
        #expect(GettingStartedCopy.noScheduleYet == "No schedule yet")
    }

    @Test("Shutdown countdown names shutdown rather than sleep")
    func countdownDescribesShutdown() {
        var workflow = ShutdownWorkflow()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        workflow.update(
            now: now,
            isLocked: true,
            isEnabled: true,
            delayMinutes: 10,
            controller: ShutdownControllerSpy(results: [])
        )
        #expect(workflow.statusLine(now: now) == "Your Mac will shut down in 10:00.")
    }

    @Test("Consent copy limits the approval promise to supported requests")
    func consentNamesTheRequests() {
        #expect(AIConsentPolicy.queue
            .rationale ==
            "Curfew asks before applying an AI-requested extension or schedule change.")
    }

    @Test("Default reflection questions describe work without judgment")
    func reflectionDefaultsStayNeutral() {
        #expect(ReflectionDefaults.morningPrompts[0].text == "What is today for?")
        #expect(ReflectionDefaults.morningPrompts[1].text == "How ready do you feel?")
        #expect(ReflectionDefaults.eveningPrompts[0].text == "What did you finish today?")
        #expect(ReflectionDefaults.eveningPrompts[1]
            .text == "What would you like to continue next time?")
    }

    @Test("Deferral copy names a bounded shutdown delay")
    func deferralNamesShutdownDelay() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let gate = ProtectedWorkDeferral()
        #expect(gate.statusLine(now: now, decision: .deferred(until: now.addingTimeInterval(300)))
            == "Protected work is running. Shutdown is delayed for up to 5 more min.")
    }

    /// A line under a control that restates its label, or explains what off
    /// or on means, is the interface narrating itself. None of these return.
    @Test("No screen narrates what its own controls and states already say")
    func noSelfNarration() throws {
        let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let sources = try FileManager.default
            .subpathsOfDirectory(atPath: root.appendingPathComponent("Curfew").path)
            .filter { $0.hasSuffix(".swift") }
            .map { try String(
                contentsOf: root.appendingPathComponent("Curfew/\($0)"),
                encoding: .utf8
            ) }
            .joined()
        let narration = [
            "Nothing locks until you turn it back on.",
            "Nothing locks on a schedule.",
            "Nothing locks on its own until",
            "When it's off, this Mac unlocks straight to the desktop.",
            "The sky is the same on Today, the lock, Sunrise and the screen saver.",
            "Today and Sunrise keep the sky.",
            "On the lock, the screen saver and Sunrise.",
            "The lock keeps the clock centered.",
            "Reduce Motion always keeps it still.",
            "Each one pushes curfew back.",
            "Each one gets you back in after the lock.",
            "More time and overrides refill on this day.",
            "Locks this Mac when the workday ends.",
            "Curfew opens automatically at login.",
            "Finish setup and Curfew starts keeping your schedule.",
            "Asked before the day starts.",
            "Asked when this Mac locks.",
            "Curfew asks at Sunrise and again at curfew.",
            "The Curfew helper keeps curfew in place, even if Curfew quits."
        ]
        for line in narration {
            #expect(!sources.contains(line), "\(line)")
        }
    }
}
