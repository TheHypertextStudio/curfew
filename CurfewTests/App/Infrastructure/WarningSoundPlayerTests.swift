@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct WarningSoundPlayerTests {
    private let dayOne = "2026-12-7"
    private let dayTwo = "2026-12-8"

    @Test("Default settings enable fallback warning chime")
    func defaultEnablesFallbackChime() {
        #expect(CurfewSettings.default.warningFallbackSoundEnabled)
    }

    @Test("Legacy payloads without warningFallbackSoundEnabled decode to true")
    func legacyPayloadDefaultsToTrue() throws {
        let data = try JSONEncoder().encode(CurfewSettings.default)
        var raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        raw.removeValue(forKey: "warningFallbackSoundEnabled")
        let legacyData = try JSONSerialization.data(withJSONObject: raw)

        let decoded = try JSONDecoder().decode(CurfewSettings.self, from: legacyData)
        #expect(decoded.warningFallbackSoundEnabled)
    }

    @Test(arguments: [false, true])
    func fallbackSoundSettingRoundTripsThroughJSON(enabled: Bool) throws {
        var settings = CurfewSettings.default
        settings.warningFallbackSoundEnabled = enabled
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(CurfewSettings.self, from: encoded)
        #expect(decoded.warningFallbackSoundEnabled == enabled)
    }

    @Test("Policy emits each cue once when enabled and notifications are denied")
    func emitsEachCueOnceWhenDenied() {
        var policy = WarningSoundPolicy()
        assertFullDeniedSequence(on: &policy, dayToken: dayOne)
    }

    @Test("Policy suppresses all cues when notifications are authorized")
    func suppressesWhenNotificationsAuthorized() {
        var policy = WarningSoundPolicy()
        let stages: [(WarningStage, Int)] = [
            (.none, 3600),
            (.thirtyMinutes, 1800),
            (.fifteenMinutes, 900),
            (.fiveMinutes, 300),
            (.twoMinutes, 120),
            (.oneMinute, 60),
            (.oneMinute, 10),
            (.lockout, 0)
        ]

        for (stage, seconds) in stages {
            let cue = policy.cue(
                for: stage,
                secondsRemaining: seconds,
                enabled: true,
                notificationsAuthorized: true,
                dayToken: dayOne
            )
            #expect(cue == nil)
        }
    }

    @Test("Policy suppresses all cues when toggle is disabled")
    func suppressesWhenDisabled() {
        var policy = WarningSoundPolicy()
        let stages: [(WarningStage, Int)] = [
            (.fiveMinutes, 300),
            (.oneMinute, 60),
            (.oneMinute, 5)
        ]

        for (stage, seconds) in stages {
            let cue = policy.cue(
                for: stage,
                secondsRemaining: seconds,
                enabled: false,
                notificationsAuthorized: false,
                dayToken: dayOne
            )
            #expect(cue == nil)
        }
    }

    @Test("Policy suppresses non-chime stages even when enabled and denied")
    func suppressesNonChimeStages() {
        var policy = WarningSoundPolicy()
        let quietStages: [(WarningStage, Int)] = [
            (.none, 3600),
            (.thirtyMinutes, 1800),
            (.fifteenMinutes, 900),
            (.twoMinutes, 120),
            (.lockout, 0)
        ]

        for (stage, seconds) in quietStages {
            let cue = policy.cue(
                for: stage,
                secondsRemaining: seconds,
                enabled: true,
                notificationsAuthorized: false,
                dayToken: dayOne
            )
            #expect(cue == nil)
        }
    }

    @Test("Policy resets cue deduplication when dayToken rolls over")
    func resetsOnDayRollover() {
        var policy = WarningSoundPolicy()
        assertFullDeniedSequence(on: &policy, dayToken: dayOne)
        assertFullDeniedSequence(on: &policy, dayToken: dayTwo)
    }

    @Test("SystemWarningSoundPlayer fires only when denied and deduplicates per day")
    @MainActor
    func firesWhenDeniedAndDeduplicatesPerDay() async {
        var played: [WarningSoundCue] = []
        let calendar = Calendar(identifier: .gregorian)
        let firstDay = Date(timeIntervalSince1970: 1_796_630_400)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: firstDay) ?? firstDay

        let player = SystemWarningSoundPlayer(
            authorizationProvider: { false },
            playSound: { played.append($0) },
            calendar: calendar
        )
        await player.refreshAuthorization()

        let ticks: [(WarningStage, Int)] = [
            (.thirtyMinutes, 1800),
            (.fiveMinutes, 300),
            (.fiveMinutes, 299),
            (.twoMinutes, 120),
            (.oneMinute, 60),
            (.oneMinute, 45),
            (.oneMinute, 10),
            (.oneMinute, 5),
            (.lockout, 0)
        ]
        for (stage, seconds) in ticks {
            player.update(enabled: true, stage: stage, secondsRemaining: seconds, now: firstDay)
        }
        #expect(played == [.fiveMinutes, .oneMinute, .finalTenSeconds])

        player.update(enabled: true, stage: .fiveMinutes, secondsRemaining: 300, now: nextDay)
        #expect(played == [.fiveMinutes, .oneMinute, .finalTenSeconds, .fiveMinutes])
    }

    @Test("SystemWarningSoundPlayer resolves authorization asynchronously on update")
    @MainActor
    func resolvesAuthorizationAsynchronouslyOnUpdate() async {
        var played: [WarningSoundCue] = []
        let now = Date(timeIntervalSince1970: 1_796_630_400)

        let player = SystemWarningSoundPlayer(
            authorizationProvider: { false },
            playSound: { played.append($0) }
        )

        player.update(enabled: true, stage: .fiveMinutes, secondsRemaining: 300, now: now)
        #expect(played.isEmpty)

        for _ in 0 ..< 20 where played.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(played == [.fiveMinutes])
    }

    @Test("SystemWarningSoundPlayer stays silent when notifications are authorized")
    @MainActor
    func staysSilentWhenAuthorized() async {
        var played: [WarningSoundCue] = []
        let now = Date(timeIntervalSince1970: 1_796_630_400)

        let player = SystemWarningSoundPlayer(
            authorizationProvider: { true },
            playSound: { played.append($0) }
        )
        await player.refreshAuthorization()

        player.update(enabled: true, stage: .fiveMinutes, secondsRemaining: 300, now: now)
        player.update(enabled: true, stage: .oneMinute, secondsRemaining: 60, now: now)
        player.update(enabled: true, stage: .oneMinute, secondsRemaining: 5, now: now)

        #expect(played.isEmpty)
    }

    @Test("SystemWarningSoundPlayer stays silent when disabled even if denied")
    @MainActor
    func staysSilentWhenDisabled() async {
        var played: [WarningSoundCue] = []
        let now = Date(timeIntervalSince1970: 1_796_630_400)

        let player = SystemWarningSoundPlayer(
            authorizationProvider: { false },
            playSound: { played.append($0) }
        )
        await player.refreshAuthorization()

        player.update(enabled: false, stage: .fiveMinutes, secondsRemaining: 300, now: now)
        player.update(enabled: false, stage: .oneMinute, secondsRemaining: 60, now: now)
        player.update(enabled: false, stage: .oneMinute, secondsRemaining: 5, now: now)

        #expect(played.isEmpty)
    }

    @Test("NoOpWarningSoundPlayer accepts updates without side effects")
    @MainActor
    func noOpPlayerAcceptsUpdates() {
        let player: any WarningSoundPlaying = NoOpWarningSoundPlayer()
        player.update(
            enabled: true,
            stage: .fiveMinutes,
            secondsRemaining: 300,
            now: Date(timeIntervalSince1970: 1_796_630_400)
        )
    }

    private struct CueExpectation {
        let stage: WarningStage
        let secondsRemaining: Int
        let expected: WarningSoundCue?
    }

    private func assertFullDeniedSequence(
        on policy: inout WarningSoundPolicy,
        dayToken: String
    ) {
        let sequence = [
            CueExpectation(stage: .fiveMinutes, secondsRemaining: 300, expected: .fiveMinutes),
            CueExpectation(stage: .fiveMinutes, secondsRemaining: 299, expected: nil),
            CueExpectation(stage: .oneMinute, secondsRemaining: 60, expected: .oneMinute),
            CueExpectation(stage: .oneMinute, secondsRemaining: 11, expected: nil),
            CueExpectation(stage: .oneMinute, secondsRemaining: 10, expected: .finalTenSeconds),
            CueExpectation(stage: .oneMinute, secondsRemaining: 1, expected: nil)
        ]

        for step in sequence {
            let actual = policy.cue(
                for: step.stage,
                secondsRemaining: step.secondsRemaining,
                enabled: true,
                notificationsAuthorized: false,
                dayToken: dayToken
            )
            #expect(actual == step.expected)
        }
    }
}

struct WarningSoundWiringTests {
    @Test("CurfewAppModel.tick forwards fallback sound updates when notifications are denied")
    @MainActor
    func modelTickForwardsFallbackSoundUpdates() async throws {
        var played: [WarningSoundCue] = []
        let player = SystemWarningSoundPlayer(
            authorizationProvider: { false },
            playSound: { played.append($0) }
        )
        await player.refreshAuthorization()

        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = store.load()
        settings.hasCompletedInitialSetup = true
        settings.warningFallbackSoundEnabled = true
        for day in Weekday.allCases {
            settings.schedule.rules[day] = DayRule(
                isDayOff: false,
                lockMinutes: 18 * 60,
                unlockMinutes: 7 * 60
            )
        }
        store.save(settings)

        let calendar = Calendar.current
        let warningNow = try #require(calendar.date(
            bySettingHour: 17,
            minute: 55,
            second: 30,
            of: Date()
        ))
        let model = CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            warningSoundPlayer: player,
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true),
            enforcementClock: { warningNow }
        )
        model.tick()
        #expect(played == [.fiveMinutes])
    }

    @Test("Clamped seconds helper and CurfewAppModel.tick do not overflow on Int.max minutes")
    @MainActor
    func secondsHelperAndTickDoNotOverflowWhenMinutesIsIntMax() {
        #expect(
            WarningNoticeContent.secondsRemaining(
                lockDate: nil, minutesRemaining: .max, now: Date()
            ) == 86400
        )

        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults),
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            warningSoundPlayer: NoOpWarningSoundPlayer(),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accessibilityAuthorization: FakeAccessibilityAuthorization(trusted: true)
        )
        model.state = CurfewEvaluation(
            phase: .locked, warningStage: .lockout, minutesRemaining: .max,
            canRequestExtension: false, lockDate: nil, unlockDate: nil
        )
        model.tick()
    }
}
