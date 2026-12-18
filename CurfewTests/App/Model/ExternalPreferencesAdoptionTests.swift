@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

@MainActor
struct ExternalPreferencesAdoptionTests {
    @Test("Adopts Sunrise, wake, consent, and weekly limit edits without restarting the app")
    func adoptsExternalPreferencesLive() throws {
        let fixture = try makeFixture(prefix: "ext-adopt")
        defer { fixture.cleanup() }
        var initial = fixture.store.load()
        initial.hasCompletedInitialSetup = true
        for day in Weekday.allCases {
            initial.schedule.rules[day] = DayRule(
                isDayOff: false, lockMinutes: 18 * 60, unlockMinutes: 7 * 60
            )
        }
        fixture.store.save(initial)
        fixture.store.saveAutomaticScheduleConsent(true)

        // A locked Mac rightly refuses looser consent and limits, so the edits
        // land at midday rather than whenever the test happens to run.
        let workingClock = try #require(Calendar.current.date(
            from: DateComponents(year: 2026, month: 12, day: 14, hour: 12, minute: 0)
        ))
        let model = fixture.makeModel(clock: workingClock)
        defer { model.stopEnforcementForUninstall() }
        model.completeInitialization()
        try #require(model.state.phase == .working)
        try #require(model.isSunriseEnabled)
        try #require(model.automaticScheduleEnabled)

        var reflection = fixture.store.loadReflectionConfiguration()
        reflection.morningEnabled = false
        fixture.store.saveReflectionConfiguration(reflection)

        let shortcut = SunriseShortcut(identifier: "sc-1", name: "Morning Prep")
        SunrisePreferencesStore(defaults: fixture.defaults).save(
            SunrisePreferences(shortcut: shortcut)
        )
        RestAppearancePreferencesStore(defaults: fixture.defaults).save(
            RestAppearancePreferences(
                sunriseWakeEnabled: true, sunriseLeadMinutes: 20, sunriseOnBatteryEnabled: true
            )
        )
        fixture.store.saveAutomaticScheduleConsent(false)

        var updated = try fixture.store.loadChecked()
        updated.extensionDurationMinutes = 25
        updated = WeeklyLimitPolicy().request(
            .extensionCount, value: 6, in: updated, at: model.currentTime
        )
        fixture.store.save(updated)

        try fixture.coordinator.markChanged()
        model.refreshDisplayState()

        #expect(!model.isSunriseEnabled)
        #expect(model.sunrisePreferences.shortcut == shortcut)
        #expect(model.restAppearance.sunriseWakeEnabled)
        #expect(model.restAppearance.sunriseLeadMinutes == 20)
        #expect(model.restAppearance.sunriseOnBatteryEnabled)
        #expect(!model.automaticScheduleEnabled)
        #expect(model.settings.extensionDurationMinutes == 25)
        #expect(model.settings.pendingLimitChanges.count == 1)
    }

    @Test("External consent turn-off is ignored while this Mac is locked")
    func ignoresConsentTurnOffWhileLocked() throws {
        let fixture = try makeFixture(prefix: "ext-adopt-locked")
        defer { fixture.cleanup() }
        var initial = fixture.store.load()
        initial.hasCompletedInitialSetup = true
        for day in Weekday.allCases {
            initial.schedule.rules[day] = DayRule(
                isDayOff: false, lockMinutes: 18 * 60, unlockMinutes: 7 * 60
            )
        }
        fixture.store.save(initial)
        fixture.store.saveAutomaticScheduleConsent(true)

        let lockClock = try #require(Calendar.current.date(
            from: DateComponents(year: 2026, month: 12, day: 14, hour: 23, minute: 0)
        ))
        let model = fixture.makeModel(clock: lockClock)
        defer { model.stopEnforcementForUninstall() }
        model.completeInitialization()
        try #require(model.state.phase == .locked)

        fixture.store.saveAutomaticScheduleConsent(false)
        try fixture.coordinator.markChanged()
        model.refreshDisplayState()

        #expect(model.automaticScheduleEnabled)
    }

    @MainActor
    private struct AdoptionFixture {
        let suite: String
        let defaults: UserDefaults
        let directory: URL
        let store: CurfewSettingsStore
        let coordinator: ExternalPreferencesCoordinator

        func makeModel(clock: Date? = nil) -> CurfewAppModel {
            CurfewAppModel(
                settingsStore: store,
                appRouter: AppRouterSpy(),
                flavor: .production,
                featureFlags: FeatureFlags(
                    widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                    privilegedHelperEnabled: false, calendarEnabled: false
                ),
                activityRecorder: NullActivityRecording(),
                lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore(),
                keyboardShield: KeyboardShieldSpy(),
                runtimeNow: clock ?? Date(),
                enforcementClock: { clock ?? Date() },
                externalPreferencesCoordinator: coordinator
            )
        }

        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture(prefix: String) throws -> AdoptionFixture {
        let suite = "CurfewExternalAdoption.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = CurfewSettingsStore(
            defaults: defaults,
            scheduleRecordURL: directory.appendingPathComponent("local-schedule.json")
        )
        let coordinator = ExternalPreferencesCoordinator(
            fileURL: directory.appendingPathComponent("external-preferences.stamp")
        )
        return AdoptionFixture(
            suite: suite, defaults: defaults, directory: directory,
            store: store, coordinator: coordinator
        )
    }
}
