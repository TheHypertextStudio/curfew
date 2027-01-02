@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

/// Separate suite covering widget snapshot metadata added after the initial mirror.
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

        let legacy = """
        {"phase":"working","minutesRemaining":60,"canRequestExtension":false,"updatedAt":"2026-12-11T22:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(WidgetEnforcementSnapshot.self, from: Data(legacy.utf8))
        #expect(decoded.voice == .standard)
        #expect(decoded.customLockedHeadline == nil)
        #expect(decoded.weekRhythm.isEmpty)
    }

    @Test("Week rhythm mirrors changes, encodes safely, and defaults empty on legacy snapshots")
    func weekRhythmReloadAndDecode() throws {
        let sink = RecordingWidgetMirrorSink()
        let mirror = WidgetMirror(sink: sink)
        let eval = CurfewEvaluation(
            phase: .working, warningStage: .none, minutesRemaining: 60,
            canRequestExtension: false, lockDate: at(22, 0),
            unlockDate: at(5, 0, day: 12)
        )
        let monday = WidgetDayRhythm(
            weekdayShort: "Mon", outcome: .respected, fillRatio: 0.94, endLabel: "5:56"
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            weekRhythm: [monday],
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 1)
        #expect(try #require(sink.snapshots.last).weekRhythm == [monday])

        let tuesday = WidgetDayRhythm(
            weekdayShort: "Tue", outcome: .extended, fillRatio: 0.88, endLabel: "6:15"
        )
        mirror.publish(WidgetPublication(
            settings: .default, evaluation: eval, deadline: at(22, 0),
            weekRhythm: [monday, tuesday],
            enforcementRunning: true, now: at(14, 0), calendar: calendar
        ))
        #expect(sink.reloads == 2)
        #expect(try #require(sink.snapshots.last).weekRhythm.count == 2)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let roundTrip = try decoder.decode(
            WidgetEnforcementSnapshot.self,
            from: encoder.encode(#require(sink.snapshots.last))
        )
        #expect(roundTrip.weekRhythm == [monday, tuesday])
    }
}
