@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// The day's script as one value. Every combination of the flags the beat is
/// built from resolves to exactly one beat, and the beat obeys the rules the
/// person relies on: only an enforced lock is a curfew, Sunrise belongs to the
/// working morning, the evening card lives inside the night or its carry-over,
/// and the dusk notice never shares the screen with the night.
@MainActor
struct CurfewBeatResolverTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let curfew = now.addingTimeInterval(240)
    private static let phases: [EnforcementPhase] = [.working, .warning, .locked, .dayOff]
    private static let stages: [WarningStage] = [
        .none, .thirtyMinutes, .fifteenMinutes, .fiveMinutes, .twoMinutes, .oneMinute, .lockout
    ]

    struct Case: CustomStringConvertible {
        var phase: EnforcementPhase
        var stage: WarningStage
        var flags: [Bool]

        var armed: Bool {
            flags[0]
        }

        var standingBy: Bool {
            flags[1]
        }

        var daybreak: Bool {
            flags[2]
        }

        var evening: Bool {
            flags[3]
        }

        var draft: Bool {
            flags[4]
        }

        var release: Bool {
            flags[5]
        }

        var composer: Bool {
            flags[6]
        }

        var ambient: Bool {
            flags[7]
        }

        var isEnforcingLockout: Bool {
            phase == .locked && !standingBy
        }

        var inputs: BeatInputs {
            var inputs = BeatInputs(now: CurfewBeatResolverTests.now)
            inputs.phase = phase
            inputs.warningStage = stage
            inputs.secondsRemaining = 240
            inputs.upcomingCurfew = phase == .warning ? CurfewBeatResolverTests.curfew : nil
            inputs.presentsEnforcement = armed
            inputs.isEnforcingLockout = isEnforcingLockout
            inputs.isDaybreakPresented = daybreak
            inputs.isEveningReflectionPending = evening
            inputs.hasEveningDraft = draft
            inputs.isTemporaryRestRelease = release
            inputs.isOverrideComposerVisible = composer
            inputs.isHandoffAmbient = ambient
            inputs.restriction = isEnforcingLockout
                ? .lockedUntil(CurfewBeatResolverTests.curfew) : .released
            return inputs
        }

        var beat: CurfewBeat {
            CurfewBeatResolver.resolve(inputs)
        }

        var description: String {
            "phase \(phase) stage \(stage) armed \(armed) standingBy \(standingBy) "
                + "daybreak \(daybreak) evening \(evening) draft \(draft) release \(release) "
                + "composer \(composer) ambient \(ambient) -> \(beat)"
        }
    }

    /// Every phase and stage against all 256 settings of the eight flags.
    static var allCases: [Case] {
        let flagSets = (0 ..< 256).map { bits in (0 ..< 8).map { bits & (1 << $0) != 0 } }
        return phases.flatMap { phase in
            stages.flatMap { stage in
                flagSets.map { Case(phase: phase, stage: stage, flags: $0) }
            }
        }
    }

    @Test("Every combination resolves to exactly one beat")
    func exactlyOneBeat() {
        for item in Self.allCases {
            let scene = item.beat.scene
            let matches = [
                scene == .offstage, scene.isDusk, scene.isCurfew, scene.isSunrise,
                scene.isEvening
            ].filter(\.self).count
            #expect(matches == 1, "\(item)")
        }
    }

    @Test("Only an enforced lock is a curfew beat")
    func curfewOnlyWhenEnforced() {
        for item in Self.allCases {
            let enforced = item.isEnforcingLockout && item.armed
            #expect(item.beat.scene.isCurfew == enforced, "\(item)")
        }
    }

    @Test("Sunrise shows only in the working day with its gate unresolved")
    func sunriseOnlyWhileWorking() {
        for item in Self.allCases where item.beat.scene.isSunrise {
            #expect(item.phase == .working && item.daybreak, "\(item)")
        }
    }

    @Test("The evening card lives inside the night or its carry-over only")
    func eveningPanelPlacement() {
        for item in Self.allCases {
            let beat = item.beat
            if beat.panel == .eveningReflection {
                #expect(item.evening, "\(item)")
                #expect(beat.scene.isCurfew || beat.scene.isEvening, "\(item)")
            }
            if beat.scene.isEvening {
                #expect(item.evening && item.draft && !item.release, "\(item)")
                #expect(item.phase == .working || item.phase == .dayOff, "\(item)")
                #expect(beat.panel == .eveningReflection, "\(item)")
            }
        }
    }

    @Test("The dusk notice never appears with the night")
    func duskNeverWithCurfew() {
        for item in Self.allCases {
            let beat = item.beat
            if beat.scene.isDusk {
                #expect(item.phase == .warning && item.armed, "\(item)")
                #expect(!item.isEnforcingLockout, "\(item)")
            } else {
                #expect(beat.notice == nil, "\(item)")
            }
        }
    }

    @Test("Only the night, Sunrise and the evening carry-over cover the screen")
    func coveringBeats() {
        for item in Self.allCases {
            let beat = item.beat
            let scene = beat.scene
            let covers = scene.isCurfew || scene.isSunrise || scene.isEvening
            #expect((beat.windowMode == .covering) == covers, "\(item)")
            if scene.isDusk {
                #expect(beat.windowMode == .passThrough, "\(item)")
            }
            if beat == .offstage {
                #expect(beat.windowMode == .hidden, "\(item)")
            }
        }
    }

    @Test("The screen saver handoff is a mode of the night, never a new scene")
    func ambientWrapsTheNight() {
        for item in Self.allCases {
            if case .ambient(let underlying) = item.beat {
                #expect(underlying.scene.isCurfew, "\(item)")
                #expect(item.ambient, "\(item)")
            }
            if item.ambient, item.beat.scene.isCurfew {
                #expect(item.beat.isAmbient, "\(item)")
            }
        }
    }

    @Test("A disarmed Curfew still draws an open Sunrise gate")
    func disarmedSunriseIsDrawn() {
        var inputs = BeatInputs(now: Self.now)
        inputs.presentsEnforcement = false
        inputs.isDaybreakPresented = true
        inputs.sunrise = SunriseBeat(pageIndex: 0, pageCount: 2, lastNightNote: "Ship it")
        #expect(CurfewBeatResolver.resolve(inputs)
            == .sunrise(SunriseBeat(pageIndex: 0, pageCount: 2, lastNightNote: "Ship it")))
    }

    @Test("The override composer takes the panel ahead of the evening card")
    func composerAheadOfEvening() {
        var inputs = BeatInputs(now: Self.now)
        inputs.phase = .locked
        inputs.isEnforcingLockout = true
        inputs.isEveningReflectionPending = true
        inputs.isOverrideComposerVisible = true
        #expect(CurfewBeatResolver.resolve(inputs).panel == .overrideComposer)
        inputs.isOverrideComposerVisible = false
        #expect(CurfewBeatResolver.resolve(inputs).panel == .eveningReflection)
    }

    @Test("A dismissed early notice leaves the dusk dim in place")
    func dismissedNoticeKeepsDim() {
        var inputs = BeatInputs(now: Self.now)
        inputs.phase = .warning
        inputs.warningStage = .thirtyMinutes
        inputs.upcomingCurfew = Self.now.addingTimeInterval(1800)
        inputs.noticeDismissal.dismiss(.thirtyMinutes)
        guard case .dusk(let dusk) = CurfewBeatResolver.resolve(inputs) else {
            Issue.record("Expected dusk")
            return
        }
        #expect(dusk.showsBackdrop)
        #expect(dusk.notice == nil)
    }

    @Test("The notice that ran out of time stays gone for that curfew")
    func expiredNoticeStaysGone() {
        var inputs = BeatInputs(now: Self.now)
        inputs.phase = .warning
        inputs.warningStage = .oneMinute
        inputs.upcomingCurfew = Self.curfew
        #expect(CurfewBeatResolver.resolve(inputs).notice != nil)
        inputs.expiredNoticeCurfew = Self.curfew
        #expect(CurfewBeatResolver.resolve(inputs).notice == nil)
        #expect(CurfewBeatResolver.resolve(inputs).windowMode == .passThrough)
    }
}
