import ArgumentParser
@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct ScheduleCommandTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func command(_ arguments: [String]) throws -> ScheduleSetCommand {
        try #require(CurfewCLI.parseAsRoot(["schedule", "set"] + arguments) as? ScheduleSetCommand)
    }

    private static var configured: CurfewSettings {
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        return settings
    }

    @Test("Several weekdays, or all, change in one edit")
    func multipleWeekdays() throws {
        let next = try Self.command([
            "all",
            "--lock",
            "22:00",
            "--unlock",
            "05:00",
            "--day-off",
            "false"
        ])
        .plan(settings: Self.configured, automaticScheduleEnabled: true, now: Self.now)
        let proposed = try #require(next.pendingScheduleChange?.proposedSchedule)
        for day in Weekday.allCases {
            #expect(proposed.rule(for: day).lockMinutes == 22 * 60)
            #expect(proposed.rule(for: day).unlockMinutes == 5 * 60)
            #expect(!proposed.rule(for: day).isDayOff)
        }
        let pair = try Self.command(["saturday", "Sunday", "--day-off", "false"])
        #expect(try pair.selectedWeekdays() == [.saturday, .sunday])
    }

    @Test("A second command builds on the pending change")
    func stacksOnPending() throws {
        let first = try Self.command(["saturday", "--day-off", "false"])
            .plan(settings: Self.configured, automaticScheduleEnabled: true, now: Self.now)
        let second = try Self.command(["sunday", "--day-off", "false"])
            .plan(settings: first, automaticScheduleEnabled: true, now: Self.now)
        let proposed = try #require(second.pendingScheduleChange?.proposedSchedule)
        #expect(!proposed.rule(for: .saturday).isDayOff)
        #expect(!proposed.rule(for: .sunday).isDayOff)
    }

    @Test("Schedule editing rejects unsupported input and protects hours rules")
    func scheduleInput() throws {
        for arguments in [
            ["mon", "--lock", "22:00"],
            ["monday", "--lock", "24:00"],
            ["monday", "--lock", "9:30"],
            ["monday", "--unlock", "21:60"],
            ["monday"],
            ["--lock", "22:00"]
        ] {
            #expect(throws: (any Error).self) {
                _ = try CurfewCLI.parseAsRoot(["schedule", "set"] + arguments)
            }
        }
        var settings = Self.configured
        settings.schedule = WeeklySchedule(rules: [.monday: DayRule(
            isDayOff: false, lockMinutes: 1080, unlockMinutes: 480, mode: .hours,
            hoursLimitMinutes: 240
        )])
        #expect(throws: CLIError.self) {
            _ = try Self.command(["monday", "--lock", "22:00"])
                .plan(settings: settings, automaticScheduleEnabled: true, now: Self.now)
        }
    }

    @Test("JSON reports the resulting schedule and whether it was saved")
    func editJSON() throws {
        let next = try Self.command(["saturday", "--day-off", "false", "--dry-run"])
            .plan(settings: Self.configured, automaticScheduleEnabled: true, now: Self.now)
        let object = try ScheduleSetCommand.jsonObject(
            result: next, changed: true, saved: false, dryRun: true
        )
        #expect(object["saved"] as? Bool == false)
        #expect(object["dry_run"] as? Bool == true)
        #expect(object["pending_change"] != nil)
        #expect(object["status"] == nil)
    }

    @Test("Default and explicit schedule inspection use the same command")
    func scheduleInspectionRoutes() throws {
        for arguments in [["schedule"], ["schedule", "show", "--json"]] {
            let command = try CurfewCLI.parseAsRoot(arguments)
            #expect(type(of: command).configuration.commandName == "show")
        }
    }

    @Test("Schedule JSON identifies inactive saved rules and hours triggers")
    func inactiveSchedule() throws {
        var settings = CurfewSettings.default
        settings.schedule = WeeklySchedule(rules: [.monday: DayRule(
            isDayOff: false,
            lockMinutes: 1080,
            unlockMinutes: 480,
            mode: .hours,
            hoursLimitMinutes: 240
        )])
        let object = try JSONSerialization.jsonObject(with: ScheduleCommand.jsonData(
            settings: settings,
            automaticScheduleEnabled: false
        )) as? [String: Any]
        #expect(object?["automatic_schedule_enabled"] as? Bool == false)
        let days = try #require(object?["days"] as? [[String: Any]])
        let monday = try #require(days.first { $0["day"] as? String == "Mon" })
        #expect(monday["mode"] as? String == "hours")
        #expect(monday["hours_limit_seconds"] as? Int == 14400)
        #expect(monday["hours_limit_minutes"] == nil)
    }

    @Test("Schedule JSON retains the pending schedule and effective date")
    func pendingChange() throws {
        var settings = CurfewSettings.default
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        settings.pendingScheduleChange = PendingScheduleChange(
            proposedSchedule: settings.schedule,
            requestedAt: now,
            effectiveAt: now.addingTimeInterval(86400),
            classification: .weaker
        )
        let object = try JSONSerialization.jsonObject(with: ScheduleCommand.jsonData(
            settings: settings,
            automaticScheduleEnabled: true
        )) as? [String: Any]
        let pending = try #require(object?["pending_change"] as? [String: Any])
        #expect(pending["effective_at"] as? String == ISO8601DateFormatter()
            .string(from: now.addingTimeInterval(86400)))
        #expect((pending["days"] as? [Any])?.count == 7)
    }
}
