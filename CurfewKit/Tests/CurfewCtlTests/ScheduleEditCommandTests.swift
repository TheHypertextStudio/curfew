import ArgumentParser
@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct ScheduleEditCommandTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static var configured: CurfewSettings {
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        return settings
    }

    private static func command<T: ParsableCommand>(
        _ type: T.Type, _ arguments: [String]
    ) throws -> T {
        try #require(CurfewCLI.parseAsRoot(["schedule"] + arguments) as? T)
    }

    private static func plan(
        _ arguments: [String], settings: CurfewSettings = configured, enabled: Bool = true
    ) throws -> CurfewSettings {
        try command(ScheduleSetCommand.self, ["set"] + arguments)
            .plan(settings: settings, automaticScheduleEnabled: enabled, now: now)
    }

    @Test("Mode and work hours change the trigger for the named days")
    func modeAndHours() throws {
        let hours = try #require(Self.plan(["monday", "--mode", "hours", "--hours", "7.5"])
            .pendingScheduleChange?.proposedSchedule.rule(for: .monday))
        #expect(hours.mode == .hours)
        #expect(hours.hoursLimitMinutes == 450)

        let combined = try #require(Self.plan(["tuesday", "--mode", "both"])
            .pendingScheduleChange?.proposedSchedule.rule(for: .tuesday))
        #expect(combined.mode == .combined)
        #expect(combined.hoursLimitMinutes == DayRule.defaultHoursLimitMinutes)
    }

    @Test("Lock times stay editable on a day that locks after hours worked")
    func hoursDayLockTime() throws {
        var settings = Self.configured
        settings.schedule.rules[.monday] = DayRule(
            isDayOff: false, lockMinutes: 1080, unlockMinutes: 480, mode: .hours,
            hoursLimitMinutes: 240
        )
        let next = try Self.plan(["monday", "--lock", "22:00", "--hours", "6"], settings: settings)
        let rule = try #require(next.pendingScheduleChange?.proposedSchedule.rule(for: .monday))
        #expect(rule.lockMinutes == 22 * 60)
        #expect(rule.hoursLimitMinutes == 360)
        #expect(rule.mode == .hours)
    }

    @Test("A curfew at or after midnight ends that night, not the start of the same day")
    func midnightLockEndsTheNight() throws {
        let midnight = try #require(Self.plan(["friday", "--lock", "00:00", "--unlock", "08:00"])
            .pendingScheduleChange?.proposedSchedule.rule(for: .friday))
        #expect(midnight.lockMinutes == 24 * 60)
        #expect(midnight.unlockMinutes == 8 * 60)

        let late = try #require(Self.plan(["friday", "--lock", "00:30"])
            .pendingScheduleChange?.proposedSchedule.rule(for: .friday))
        #expect(late.lockMinutes == 24 * 60 + 30)
    }

    @Test("A work-hour limit needs a day that locks after hours worked")
    func hoursNeedsHoursMode() {
        #expect(throws: CLIError.self) {
            _ = try Self.plan(["monday", "--hours", "6"])
        }
        for arguments in [
            ["monday", "--mode", "weekly"],
            ["monday", "--mode", "hours", "--hours", "0.5"],
            ["monday", "--mode", "hours", "--hours", "17"],
            ["monday", "--mode", "hours", "--hours", "7.333"],
            ["monday", "--mode", "hours", "--hours", "nan"]
        ] {
            #expect(throws: (any Error).self) {
                _ = try CurfewCLI.parseAsRoot(["schedule", "set"] + arguments)
            }
        }
    }

    @Test("A preset replaces the whole week through the same cooldown")
    func preset() throws {
        let pending = try Self.plan(["--preset", "startup-hours"])
        #expect(pending.pendingScheduleChange?.proposedSchedule == .startupHours)
        let direct = try Self.plan(["--preset", "half-day"], enabled: false)
        #expect(direct.schedule == .halfDay)
        #expect(direct.pendingScheduleChange == nil)
        for arguments in [
            ["--preset", "weekends"],
            ["monday", "--preset", "half-day"],
            ["--preset", "half-day", "--lock", "22:00"],
            []
        ] {
            #expect(throws: (any Error).self) {
                _ = try CurfewCLI.parseAsRoot(["schedule", "set"] + arguments)
            }
        }
    }

    @Test("Saving a schedule edit writes the journal and stamps the running app")
    func saveStamps() throws {
        let fixture = try CLIStoreFixture()
        defer { fixture.cleanup() }
        let settings = try fixture.store.loadChecked()
        let next = try Self.plan(["saturday", "--day-off", "false"], settings: settings)

        let preview = try ScheduleWrite.save(
            ScheduleWrite.Outcome(before: settings, after: next, dryRun: true),
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now
        ) { _ in true }
        #expect(!preview.saved)
        #expect(fixture.coordinator.currentToken() == nil)

        let outcome = try ScheduleWrite.save(
            ScheduleWrite.Outcome(before: settings, after: next, dryRun: false),
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now
        ) { _ in true }
        #expect(outcome.saved)
        #expect(try fixture.store.loadChecked().pendingScheduleChange == next.pendingScheduleChange)
        #expect(fixture.coordinator.currentToken() != nil)
    }

    @Test("Cancel withdraws the waiting change and keeps the schedule in force")
    func cancel() throws {
        let fixture = try CLIStoreFixture()
        defer { fixture.cleanup() }
        let settings = try fixture.store.loadChecked()
        try fixture.seed(Self.plan(["saturday", "--day-off", "false"], settings: settings))
        let command = try Self.command(ScheduleCancelCommand.self, ["cancel"])

        let outcome = try command.perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now
        ) { _ in true }
        #expect(outcome.saved)
        let saved = try fixture.store.loadChecked()
        #expect(saved.pendingScheduleChange == nil)
        #expect(saved.schedule == settings.schedule)
        #expect(fixture.coordinator.currentToken() != nil)

        let again = try command.perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now
        ) { _ in Issue.record("Nothing waits, so nothing to confirm."); return true }
        #expect(!again.changed)
    }

    @Test("Schedule edits refuse an install that has not finished setup")
    func setupRequired() throws {
        let fixture = try CLIStoreFixture(setupComplete: false)
        defer { fixture.cleanup() }
        #expect(throws: CLIError.self) {
            _ = try Self.command(ScheduleCancelCommand.self, ["cancel"]).perform(
                store: fixture.store, coordinator: fixture.coordinator, now: Self.now
            ) { _ in true }
        }
        #expect(throws: CLIError.self) {
            _ = try Self.command(ScheduleAutoCommand.self, ["auto"]).perform(
                store: fixture.store, coordinator: fixture.coordinator, now: Self.now
            ) { _ in true }
        }
    }
}
