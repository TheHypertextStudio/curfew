@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// A widget host that records what the app wrote and how often it asked
/// WidgetKit for a new timeline.
@MainActor
final class RecordingWidgetMirrorSink: WidgetMirrorSink {
    private(set) var settings: [CurfewSettings] = []
    private(set) var snapshots: [WidgetEnforcementSnapshot] = []
    private(set) var reloads = 0
    private(set) var controlReloads = 0

    func write(settings: CurfewSettings) throws {
        self.settings.append(settings)
    }

    func write(enforcement snapshot: WidgetEnforcementSnapshot) throws {
        snapshots.append(snapshot)
    }

    func reloadTimelines() {
        reloads += 1
    }

    func reloadControls() {
        controlReloads += 1
    }
}

/// The app publishes what the widget computes its timeline from exactly when
/// any of it changes, and never on a tick that changed nothing.
@MainActor
struct WidgetMirrorTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int, _ second: Int = 0, day: Int = 11) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second
        )) ?? .distantPast
    }

    private func working(until deadline: Date, lock: Date? = nil) -> CurfewEvaluation {
        CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 60,
            canRequestExtension: false, lockDate: lock ?? deadline,
            unlockDate: at(5, 0, day: 12)
        )
    }

    private func publication(
        _ evaluation: CurfewEvaluation,
        deadline: Date?,
        settings: CurfewSettings = .default,
        running: Bool = true,
        now: Date? = nil,
        timeZone: TimeZone? = nil
    ) -> WidgetPublication {
        var calendar = calendar
        if let timeZone {
            calendar.timeZone = timeZone
        }
        return WidgetPublication(
            settings: settings, evaluation: evaluation, deadline: deadline,
            enforcementRunning: running, now: now ?? at(14, 0), calendar: calendar
        )
    }

    @Test("The first tick writes the settings and live state, then reloads")
    func firstPublication() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        mirror.publish(publication(working(until: at(22, 0)), deadline: at(22, 0)))
        #expect(sink.reloads == 1)
        #expect(sink.settings.count == 1)
        let snapshot = try #require(sink.snapshots.last)
        #expect(snapshot.phase == "working")
        #expect(snapshot.deadline == at(22, 0))
        #expect(snapshot.updatedAt == at(14, 0))
    }

    @Test("A tick that changes nothing the widget draws neither writes nor reloads")
    func quietTick() {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        mirror.publish(publication(working(until: at(22, 0)), deadline: at(22, 0)))
        var later = working(until: at(22, 0))
        later.minutesRemaining = 59
        mirror.publish(publication(later, deadline: at(22, 0), now: at(14, 1)))
        mirror.publish(publication(later, deadline: at(22, 0), now: at(14, 1, 30)))
        #expect(sink.reloads == 1)
        #expect(sink.controlReloads == 2)
        #expect(sink.snapshots.count == 2)
        #expect(sink.settings.count == 1)
    }

    @Test("An extension or override triggers a reload")
    func extensionAndOverrideReload() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        mirror.publish(publication(working(until: at(22, 0)), deadline: at(22, 0)))

        mirror.publish(publication(working(until: at(22, 15)), deadline: at(22, 15)))
        #expect(sink.reloads == 2)
        #expect(try #require(sink.snapshots.last).deadline == at(22, 15))

        let locked = CurfewEvaluation.locked(lockDate: at(22, 15), unlockDate: at(5, 0, day: 12))
        mirror.publish(publication(locked, deadline: at(22, 15), now: at(22, 15)))
        #expect(sink.reloads == 3)

        // The override keeps the schedule's lock and moves only the deadline.
        let override = working(until: at(22, 50, 20), lock: at(22, 15))
        mirror.publish(publication(override, deadline: at(22, 50, 20), now: at(22, 20, 20)))
        #expect(sink.reloads == 4)
        let snapshot = try #require(sink.snapshots.last)
        #expect(snapshot.deadline == at(22, 50, 20))
        #expect(snapshot.lockDate == at(22, 15))

        // The override running out locks again.
        mirror.publish(publication(locked, deadline: at(22, 15), now: at(22, 50, 20)))
        #expect(sink.reloads == 5)
    }

    @Test("A deadline that creeps by seconds waits until it moves a whole minute")
    func hoursModeCreep() {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        mirror.publish(publication(working(until: at(18, 0)), deadline: at(18, 0)))
        mirror.publish(publication(working(until: at(18, 0, 40)), deadline: at(18, 0, 40)))
        #expect(sink.reloads == 1)
        mirror.publish(publication(working(until: at(18, 1, 10)), deadline: at(18, 1, 10)))
        #expect(sink.reloads == 2)
    }

    @Test("Settings edits, arming, the day and the time zone each reload")
    func everyInputReloads() {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let state = working(until: at(22, 0))
        mirror.publish(publication(state, deadline: at(22, 0)))

        var edited = CurfewSettings.default
        edited.schedule.rules[.monday] = DayRule(
            isDayOff: true, lockMinutes: 22 * 60, unlockMinutes: 5 * 60
        )
        mirror.publish(publication(state, deadline: at(22, 0), settings: edited))
        #expect(sink.reloads == 2)
        #expect(sink.settings.last == edited)

        mirror.publish(publication(state, deadline: at(22, 0), settings: edited, running: false))
        #expect(sink.reloads == 3)

        mirror.publish(publication(
            state, deadline: at(22, 0), settings: edited, running: false,
            now: at(0, 0, day: 12)
        ))
        #expect(sink.reloads == 4)

        mirror.publish(publication(
            state, deadline: at(22, 0), settings: edited, running: false,
            now: at(0, 0, day: 12), timeZone: TimeZone(identifier: "America/New_York")
        ))
        #expect(sink.reloads == 5)
    }

    @Test("An override release past unlock is mirrored and reloads")
    func overrideReleaseMirrors() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let releaseEnd = at(7, 30, day: 12)
        let releasedEval = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 0,
            canRequestExtension: false, lockDate: at(22, 0),
            unlockDate: at(5, 0, day: 12)
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: releasedEval, deadline: nil,
            overrideUntil: releaseEnd, enforcementRunning: true,
            now: at(22, 15), calendar: calendar
        ))
        #expect(sink.reloads == 1)
        #expect(try #require(sink.snapshots.last).overrideUntil == releaseEnd)

        let extendedRelease = at(8, 0, day: 12)
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: releasedEval, deadline: nil,
            overrideUntil: extendedRelease, enforcementRunning: true,
            now: at(22, 20), calendar: calendar
        ))
        #expect(sink.reloads == 2)
        #expect(try #require(sink.snapshots.last).overrideUntil == extendedRelease)
    }

    @Test("Hours-mode idle pauses once and suppresses per-minute deadline-drift reloads")
    func hoursModeIdlePausesWithoutReloadSpam() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let activeEval = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 120,
            canRequestExtension: false, lockDate: at(16, 0),
            unlockDate: at(5, 0, day: 12), trigger: .hours
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: activeEval, deadline: at(16, 0),
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 1)

        // Entering idle triggers a single pause publication.
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: activeEval, deadline: at(16, 0),
            isCountdownPaused: true, enforcementRunning: true,
            now: at(14, 1), calendar: calendar
        ))
        #expect(sink.reloads == 2)
        #expect(try #require(sink.snapshots.last).isCountdownPaused == true)

        // Subsequent idle minutes shift the projected deadline forward without
        // changing remaining work minutes, so WidgetKit stays quiet.
        for minute in 2 ... 12 {
            let shifted = at(16, minute)
            let idleEval = CurfewEvaluation(
                phase: .working, warningStage: .none, minutesRemaining: 120,
                canRequestExtension: false, lockDate: shifted,
                unlockDate: at(5, 0, day: 12), trigger: .hours
            )
            mirror.publish(WidgetPublication(
                settings: .default, evaluation: idleEval, deadline: shifted,
                isCountdownPaused: true, enforcementRunning: true,
                now: at(14, minute), calendar: calendar
            ))
        }
        #expect(sink.reloads == 2)

        // Resuming from idle triggers one fresh publication with the live deadline.
        let resumedDeadline = at(16, 13)
        let resumedEval = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 120,
            canRequestExtension: false, lockDate: resumedDeadline,
            unlockDate: at(5, 0, day: 12), trigger: .hours
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: resumedEval, deadline: resumedDeadline,
            isCountdownPaused: false, enforcementRunning: true,
            now: at(14, 13), calendar: calendar
        ))
        #expect(sink.reloads == 3)
        #expect(try #require(sink.snapshots.last).isCountdownPaused == false)
    }

    @Test("Changing the sky palette triggers a desktop timeline reload")
    func paletteChangeReloads() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let eval = working(until: at(22, 0))
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            palette: .sundown, enforcementRunning: true,
            now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 1)
        #expect(try #require(sink.snapshots.last).palette == .sundown)

        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            palette: .warmAmber, enforcementRunning: true,
            now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 2)
        #expect(try #require(sink.snapshots.last).palette == .warmAmber)

        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            palette: .warmAmber, enforcementRunning: true,
            now: at(14, 0, 30), calendar: calendar
        ))
        #expect(sink.reloads == 2)
    }

    @Test("Waking from sleep or a clock change republishes on the next tick")
    func invalidationRepublishes() {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let state = publication(working(until: at(22, 0)), deadline: at(22, 0))
        mirror.publish(state)
        mirror.invalidate()
        mirror.publish(state)
        #expect(sink.reloads == 2)
        mirror.publish(state)
        #expect(sink.reloads == 2)
    }
}

/// Separate suite covering widget snapshot fields added after the initial mirror.
@MainActor
struct WidgetMirrorMetadataTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int, day: Int = 11) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 12, day: day, hour: hour, minute: minute
        )) ?? .distantPast
    }

    @Test("Voice and custom locked headline decode safely and trigger reloads")
    func voiceAndCustomHeadlineReloadAndDecode() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let eval = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 60,
            canRequestExtension: false, lockDate: at(22, 0),
            unlockDate: at(5, 0, day: 12)
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            voice: .standard, customLockedHeadline: nil,
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 1)
        #expect(try #require(sink.snapshots.last).voice == .standard)
        #expect(try #require(sink.snapshots.last).customLockedHeadline == nil)

        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            voice: .gentle, customLockedHeadline: nil,
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 2)
        #expect(sink.controlReloads == 2)
        #expect(try #require(sink.snapshots.last).voice == .gentle)

        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            voice: .gentle, customLockedHeadline: "Nighty night",
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 3)
        #expect(try #require(sink.snapshots.last).customLockedHeadline == "Nighty night")

        // Legacy snapshots missing voice and customLockedHeadline decode cleanly.
        let legacy = """
        {"phase":"working","minutesRemaining":60,"canRequestExtension":false,"updatedAt":"2026-12-11T22:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(WidgetEnforcementSnapshot.self, from: Data(legacy.utf8))
        #expect(decoded.voice == .standard)
        #expect(decoded.customLockedHeadline == nil)
    }
}
