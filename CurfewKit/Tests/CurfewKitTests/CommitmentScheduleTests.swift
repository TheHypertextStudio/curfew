@testable import CurfewKit
import Foundation
import Testing

@Suite("Commitment schedule")
struct CommitmentScheduleTests {
    private func date(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    @Test("The current or next scheduled window can be prepared ahead of time")
    func currentOrNext() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.monday], startMinute: 23 * 60, endMinute: 7 * 60,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let upcoming = try #require(schedule
            .currentOrNextOccurrence(at: date("2026-11-01T12:00:00Z")))
        #expect(try upcoming.startsAt == date("2026-11-03T07:00:00Z"))
        #expect(try schedule.currentOrNextOccurrence(at: date("2026-11-03T09:00:00Z")) == upcoming)
        let next = try #require(schedule.currentOrNextOccurrence(at: date("2026-11-03T15:00:00Z")))
        #expect(try next.startsAt == date("2026-11-10T07:00:00Z"))
    }

    @Test("The next window follows the first valid time through a clock change")
    func nextSpringGap() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.sunday],
            startMinute: 150,
            endMinute: 240,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let next = try #require(schedule.currentOrNextOccurrence(at: date("2026-03-07T18:00:00Z")))
        #expect(try next.startsAt == date("2026-03-08T10:00:00Z"))
    }

    @Test("An overnight occurrence belongs to the day on which it starts")
    func overnight() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.monday], startMinute: 23 * 60, endMinute: 7 * 60,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let occurrence = try #require(schedule.occurrence(containing: date("2026-11-03T09:00:00Z")))
        #expect(try occurrence.startsAt == date("2026-11-03T07:00:00Z"))
        #expect(try occurrence.endsAt == date("2026-11-03T15:00:00Z"))
        #expect(try schedule.occurrence(containing: date("2026-11-03T15:00:00Z")) == nil)
        #expect(try schedule.occurrence(containing: date("2026-11-04T09:00:00Z")) == nil)
    }

    @Test("A spring clock gap starts at the first valid time")
    func springGap() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.sunday], startMinute: 150, endMinute: 240,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let occurrence = try #require(schedule.occurrence(containing: date("2026-03-08T10:15:00Z")))
        #expect(try occurrence.startsAt == date("2026-03-08T10:00:00Z"))
        #expect(try occurrence.endsAt == date("2026-03-08T11:00:00Z"))
    }

    @Test("A repeated hour uses the first occurrence")
    func fallOverlap() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.sunday], startMinute: 90, endMinute: 150,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let occurrence = try #require(schedule.occurrence(containing: date("2026-11-01T09:30:00Z")))
        #expect(try occurrence.startsAt == date("2026-11-01T08:30:00Z"))
        #expect(try occurrence.endsAt == date("2026-11-01T10:30:00Z"))
    }

    @Test("Equal boundaries represent a full local day")
    func fullDay() throws {
        let schedule = try CommitmentSchedule(
            weekdays: [.sunday], startMinute: 0, endMinute: 0,
            timeZoneIdentifier: "America/Los_Angeles"
        )
        let occurrence = try #require(schedule.occurrence(containing: date("2026-03-08T19:00:00Z")))
        #expect(occurrence.endsAt.timeIntervalSince(occurrence.startsAt) == 23 * 3600)
    }

    @Test("Invalid schedules are rejected")
    func invalid() {
        #expect(throws: CommitmentSchedule.ValidationError.self) {
            try CommitmentSchedule(
                weekdays: [],
                startMinute: 0,
                endMinute: 60,
                timeZoneIdentifier: "UTC"
            )
        }
        #expect(throws: CommitmentSchedule.ValidationError.self) {
            try CommitmentSchedule(
                weekdays: [.monday],
                startMinute: 1440,
                endMinute: 60,
                timeZoneIdentifier: "UTC"
            )
        }
        #expect(throws: CommitmentSchedule.ValidationError.self) {
            try CommitmentSchedule(
                weekdays: [.monday],
                startMinute: 0,
                endMinute: 60,
                timeZoneIdentifier: "bad zone"
            )
        }
    }

    @Test("Restoring corrupt schedule data does not bypass validation")
    func invalidSavedSchedule() {
        let encoded = #"{"weekdays":[],"startMinute":0,"endMinute":60,"timeZoneIdentifier":"UTC"}"#
        #expect(throws: CommitmentSchedule.ValidationError.self) {
            try JSONDecoder().decode(CommitmentSchedule.self, from: Data(encoded.utf8))
        }
    }
}
