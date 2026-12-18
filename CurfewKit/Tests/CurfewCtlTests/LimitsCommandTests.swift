import ArgumentParser
@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct LimitsCommandTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func command<T: ParsableCommand>(
        _ type: T.Type,
        _ arguments: [String]
    ) throws -> T {
        try #require(CurfewCLI.parseAsRoot(["limits"] + arguments) as? T)
    }

    private static func set(
        _ arguments: [String], fixture: CLIStoreFixture, locked: Bool = false
    ) throws -> LimitsWrite.Outcome {
        try command(LimitsSetCommand.self, ["set"] + arguments).perform(
            store: fixture.store, coordinator: fixture.coordinator, now: now, locked: locked
        ) { _ in true }
    }

    @Test("Lowering applies now and raising waits like a looser schedule")
    func lowerAndRaise() throws {
        let fixture = try CLIStoreFixture()
        defer { fixture.cleanup() }
        let before = try fixture.store.loadChecked()

        let outcome = try Self.set(
            ["--extensions", "\(before.extensionWeeklyLimit + 2)", "--override-minutes", "15"],
            fixture: fixture
        )
        #expect(outcome.saved)
        let saved = try fixture.store.loadChecked()
        #expect(saved.extensionWeeklyLimit == before.extensionWeeklyLimit)
        #expect(saved.pendingLimitChange(for: .extensionCount)?.value ==
            before.extensionWeeklyLimit + 2)
        #expect(saved.overrideDurationMinutes == 15)
        #expect(fixture.coordinator.currentToken() != nil)
    }

    @Test("Limit values follow the Settings ranges and steps")
    func validation() {
        for arguments in [
            [],
            ["--extensions", "11"],
            ["--overrides", "-1"],
            ["--extension-minutes", "7"],
            ["--override-minutes", "10"]
        ] {
            #expect(throws: (any Error).self) {
                _ = try CurfewCLI.parseAsRoot(["limits", "set"] + arguments)
            }
        }
        #expect(throws: (any Error).self) {
            _ = try CurfewCLI.parseAsRoot(["limits", "cancel", "snoozes"])
        }
    }

    @Test("While this Mac is locked a raise is refused and a lower limit still applies")
    func locked() throws {
        let fixture = try CLIStoreFixture()
        defer { fixture.cleanup() }
        let before = try fixture.store.loadChecked()
        #expect(throws: CLIError.self) {
            _ = try Self.set(
                ["--overrides", "\(before.overrideWeeklyLimit + 1)"], fixture: fixture, locked: true
            )
        }
        #expect(fixture.coordinator.currentToken() == nil)
        let lowered = try Self.set(["--extension-minutes", "5"], fixture: fixture, locked: true)
        #expect(lowered.saved)
        #expect(try fixture.store.loadChecked().extensionDurationMinutes == 5)
    }

    @Test("Cancel keeps the value in force for the named limits, or for all of them")
    func cancel() throws {
        let fixture = try CLIStoreFixture()
        defer { fixture.cleanup() }
        let before = try fixture.store.loadChecked()
        _ = try Self.set([
            "--extensions", "\(before.extensionWeeklyLimit + 1)",
            "--overrides", "\(before.overrideWeeklyLimit + 1)"
        ], fixture: fixture)

        let named = try Self.command(LimitsCancelCommand.self, ["cancel", "extensions"]).perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now, locked: false
        ) { _ in true }
        #expect(named.saved)
        #expect(try fixture.store.loadChecked().pendingLimitChanges
            .map(\.limit) == [.overrideCount])

        let all = try Self.command(LimitsCancelCommand.self, ["cancel"]).perform(
            store: fixture.store, coordinator: fixture.coordinator, now: Self.now, locked: false
        ) { _ in true }
        #expect(all.saved)
        let saved = try fixture.store.loadChecked()
        #expect(saved.pendingLimitChanges.isEmpty)
        #expect(saved.overrideWeeklyLimit == before.overrideWeeklyLimit)
    }

    @Test("Limits show adds waiting raises to the budget fields")
    func showJSON() throws {
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        settings = WeeklyLimitPolicy().request(
            .overrideMinutes, value: 45, in: settings, at: Self.now
        )
        let store = EnforcementRuntimeStateStore()
        try store.save(EnforcementRuntimeState(dayToken: "2027-01-15"))
        let object = try LimitsShowCommand.jsonObject(
            settings: settings, store: store, now: Self.now, calendar: .current
        )
        #expect(object["extensions"] != nil)
        #expect(object["reset_weekday"] != nil)
        let pending = try #require(object["pending_changes"] as? [[String: Any]])
        #expect(pending.count == 1)
        #expect(pending.first?["limit"] as? String == "override_duration")
        #expect(pending.first?["duration_seconds"] as? Int == 2700)
        #expect(pending.first?["effective_at"] is String)
    }

    @Test("Budget still answers as an alias for limits show")
    func budgetAlias() throws {
        #expect(try CurfewCLI.parseAsRoot(["budget", "--json"]) is BudgetCommand)
        #expect(try CurfewCLI.parseAsRoot(["limits"]) is LimitsShowCommand)
        #expect(try CurfewCLI.parseAsRoot(["limits", "show", "--json"]) is LimitsShowCommand)
    }
}
