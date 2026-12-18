import ArgumentParser
@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

/// `schedule auto` mirrors the Schedule window's turn-on button. It only
/// turns the weekly schedule on, because the app offers no way to turn it
/// off after setup.
struct ScheduleAutoCommandTests {
    private static let calendar = Calendar.current

    /// Monday 14 December 2026 at the given local time.
    private static func monday(hour: Int) throws -> Date {
        try #require(calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 14, hour: hour)
        ))
    }

    private static func command(_ arguments: [String] = []) throws -> ScheduleAutoCommand {
        try #require(
            CurfewCLI.parseAsRoot(["schedule", "auto"] + arguments) as? ScheduleAutoCommand
        )
    }

    @Test("Turning the schedule on saves consent and stamps the running app")
    func turnsOn() throws {
        let fixture = try CLIStoreFixture(consent: false)
        defer { fixture.cleanup() }
        var prompts = 0
        let outcome = try Self.command().perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.monday(hour: 12)
        ) { _ in prompts += 1; return true }
        #expect(outcome.saved)
        #expect(!outcome.locksNow)
        #expect(prompts == 0)
        #expect(fixture.store.loadAutomaticScheduleConsent() == true)
        #expect(fixture.coordinator.currentToken() != nil)
    }

    @Test("Arming inside a curfew window asks first and saves nothing on no")
    func confirmsImmediateLock() throws {
        let fixture = try CLIStoreFixture(consent: false)
        defer { fixture.cleanup() }
        var asked: String?
        let outcome = try Self.command().perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.monday(hour: 23)
        ) { summary in asked = summary; return false }
        #expect(outcome.locksNow)
        #expect(!outcome.saved)
        #expect(asked?.contains("locks right away") == true)
        #expect(fixture.store.loadAutomaticScheduleConsent() == false)
        #expect(fixture.coordinator.currentToken() == nil)
    }

    @Test("A dry run reports the change without saving it")
    func dryRun() throws {
        let fixture = try CLIStoreFixture(consent: false)
        defer { fixture.cleanup() }
        let outcome = try Self.command(["--dry-run"]).perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.monday(hour: 23)
        ) { _ in true }
        #expect(!outcome.saved)
        #expect(outcome.dryRun)
        #expect(fixture.store.loadAutomaticScheduleConsent() == false)
        #expect(fixture.coordinator.currentToken() == nil)
    }

    @Test("Refuses when the schedule is already on or a change is waiting")
    func refusals() throws {
        let alreadyOn = try CLIStoreFixture(consent: true)
        defer { alreadyOn.cleanup() }
        #expect(throws: CLIError.self) {
            _ = try Self.command().perform(
                store: alreadyOn.store, coordinator: alreadyOn.coordinator,
                now: Self.monday(hour: 12)
            ) { _ in true }
        }

        let waiting = try CLIStoreFixture(consent: false)
        defer { waiting.cleanup() }
        var settings = try waiting.store.loadChecked()
        settings.pendingScheduleChange = try PendingScheduleChange(
            proposedSchedule: .halfDay, requestedAt: Self.monday(hour: 9),
            effectiveAt: Self.monday(hour: 9).addingTimeInterval(86400),
            classification: .weaker
        )
        try waiting.seed(settings)
        #expect(throws: CLIError.self) {
            _ = try Self.command().perform(
                store: waiting.store, coordinator: waiting.coordinator,
                now: Self.monday(hour: 12)
            ) { _ in true }
        }
        #expect(waiting.store.loadAutomaticScheduleConsent() == false)
    }

    @Test("There is no way to turn the schedule off")
    func noOff() {
        for arguments in [["off"], ["on"], ["--off"], ["false"]] {
            #expect(throws: (any Error).self) {
                _ = try CurfewCLI.parseAsRoot(["schedule", "auto"] + arguments)
            }
        }
    }
}
