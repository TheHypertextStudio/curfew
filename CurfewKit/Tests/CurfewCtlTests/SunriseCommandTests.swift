@testable import curfew_ctl
@testable import CurfewKit
import Foundation
import Testing

struct SunriseCommandTests {
    @Test("sunrise show returns enabled, wake settings in seconds, shortcut, and steps")
    func showReportsConfigurationAndSteps() throws {
        let fixture = try makeFixture(prefix: "sunrise-show")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)

        var reflection = fixture.settingsStore.loadReflectionConfiguration()
        reflection.morningEnabled = true
        fixture.settingsStore.saveReflectionConfiguration(reflection)

        RestAppearancePreferencesStore(defaults: fixture.defaults).save(
            RestAppearancePreferences(
                sunriseWakeEnabled: true, sunriseLeadMinutes: 20, sunriseOnBatteryEnabled: true
            )
        )
        let shortcut = SunriseShortcut(identifier: "sc-morning", name: "Daily Review")
        SunrisePreferencesStore(defaults: fixture.defaults).save(
            SunrisePreferences(shortcut: shortcut)
        )

        let payload = try SunriseShowCommand.jsonObject(settingsStore: fixture.settingsStore)
        #expect(payload["enabled"] as? Bool == true)
        #expect(payload["wake_enabled"] as? Bool == true)
        #expect(payload["lead_seconds"] as? Int == 1200)
        #expect(payload["on_battery"] as? Bool == true)
        let shortcutObj = try #require(payload["shortcut"] as? [String: Any])
        #expect(shortcutObj["id"] as? String == "sc-morning")
        #expect(shortcutObj["name"] as? String == "Daily Review")
        let steps = try #require(payload["steps"] as? [[String: Any]])
        #expect(!steps.isEmpty)
        #expect(steps.first?["id"] as? String == "last-night")

        let plain = try SunriseShowCommand.formatPlain(settingsStore: fixture.settingsStore)
        #expect(plain.contains("Sunrise: on"))
        #expect(plain.contains("Lead time: 20 min"))
        #expect(plain.contains("Daily Review"))
    }

    @Test("sunrise set updates preferences, preserves theme, and stamps external coordinator")
    func setUpdatesPreferencesAndStampsCoordinator() throws {
        let fixture = try makeFixture(prefix: "sunrise-set")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)
        RestAppearancePreferencesStore(defaults: fixture.defaults).save(
            RestAppearancePreferences(palette: .warmAmber)
        )

        let cmd = try SunriseSetCommand.parse([
            "--enabled", "false",
            "--wake", "true",
            "--lead-minutes", "15",
            "--on-battery", "true",
            "--shortcut-id", "sc-1",
            "--shortcut-name", "Morning Flow"
        ])
        let result = try cmd.apply(
            settingsStore: fixture.settingsStore,
            coordinator: fixture.coordinator
        )

        #expect(result["enabled"] as? Bool == false)
        #expect(result["wake_enabled"] as? Bool == true)
        #expect(result["lead_seconds"] as? Int == 900)
        #expect(result["dry_run"] as? Bool == false)
        #expect(fixture.coordinator.currentToken() != nil)

        let appearance = RestAppearancePreferencesStore(defaults: fixture.defaults).load()
        #expect(appearance.palette == .warmAmber)
        #expect(appearance.sunriseWakeEnabled)
        #expect(appearance.sunriseLeadMinutes == 15)
        #expect(appearance.sunriseOnBatteryEnabled)
        #expect(!fixture.settingsStore.loadReflectionConfiguration().morningEnabled)
        #expect(
            SunrisePreferencesStore(defaults: fixture.defaults).load().shortcut ==
                SunriseShortcut(identifier: "sc-1", name: "Morning Flow")
        )
    }

    @Test("sunrise set dry-run leaves storage untouched and rejects bad options")
    func setDryRunAndValidation() throws {
        let fixture = try makeFixture(prefix: "sunrise-dryrun")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)

        let dry = try SunriseSetCommand.parse(["--enabled", "false", "--dry-run"])
        let preview = try dry.apply(
            settingsStore: fixture.settingsStore,
            coordinator: fixture.coordinator
        )
        #expect(preview["dry_run"] as? Bool == true)
        #expect(fixture.settingsStore.loadReflectionConfiguration().morningEnabled)
        #expect(fixture.coordinator.currentToken() == nil)

        let badLead = try SunriseSetCommand.parse(["--lead-minutes", "75"])
        #expect(throws: CLIError.self) {
            try badLead.apply(
                settingsStore: fixture.settingsStore,
                coordinator: fixture.coordinator
            )
        }
        let noOp = try SunriseSetCommand.parse([])
        #expect(throws: CLIError.self) {
            try noOp.apply(settingsStore: fixture.settingsStore, coordinator: fixture.coordinator)
        }
    }

    @Test("sunrise steps list and set reorder steps and reject making last-night required")
    func stepsListAndSet() throws {
        let fixture = try makeFixture(prefix: "sunrise-steps")
        defer { fixture.cleanup() }
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        fixture.settingsStore.save(settings)

        let move = try SunriseStepsSetCommand.parse([
            "readiness", "--enabled", "true", "--required", "true", "--position", "1"
        ])
        let movedResult = try move.apply(
            settingsStore: fixture.settingsStore,
            coordinator: fixture.coordinator
        )
        #expect(movedResult["dry_run"] as? Bool == false)
        #expect(fixture.coordinator.currentToken() != nil)

        let list = try SunriseStepsListCommand.jsonObject(settingsStore: fixture.settingsStore)
        let steps = try #require(list["steps"] as? [[String: Any]])
        #expect(steps.first?["id"] as? String == "readiness")
        #expect(steps.first?["required"] as? Bool == true)

        let requireNote = try SunriseStepsSetCommand.parse(["last-night", "--required", "true"])
        #expect(throws: CLIError.self) {
            try requireNote.apply(
                settingsStore: fixture.settingsStore,
                coordinator: fixture.coordinator
            )
        }
    }

    private struct SunriseFixture {
        let suite: String
        let defaults: UserDefaults
        let directory: URL
        let settingsStore: CurfewSettingsStore
        let coordinator: ExternalPreferencesCoordinator

        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture(prefix: String) throws -> SunriseFixture {
        let suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let scheduleURL = directory.appendingPathComponent("local-schedule.json")
        return SunriseFixture(
            suite: suite,
            defaults: defaults,
            directory: directory,
            settingsStore: CurfewSettingsStore(defaults: defaults, scheduleRecordURL: scheduleURL),
            coordinator: ExternalPreferencesCoordinator(
                fileURL: directory.appendingPathComponent("external-preferences.stamp")
            )
        )
    }
}
