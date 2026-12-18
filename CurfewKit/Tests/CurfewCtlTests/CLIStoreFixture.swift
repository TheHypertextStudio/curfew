import CurfewKit
import Foundation
import Testing

/// An isolated preferences suite, schedule journal and external-preferences
/// stamp for commands that write settings.
struct CLIStoreFixture {
    let suite: String
    let defaults: UserDefaults
    let directory: URL
    let store: CurfewSettingsStore
    let coordinator: ExternalPreferencesCoordinator

    init(setupComplete: Bool = true, consent: Bool? = true) throws {
        self.suite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        self.defaults = try #require(UserDefaults(suiteName: suite))
        self.directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-ctl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recordURL = directory.appendingPathComponent("local-schedule.json")
        self.store = CurfewSettingsStore(defaults: defaults, scheduleRecordURL: recordURL)
        self.coordinator = ExternalPreferencesCoordinator(
            fileURL: directory.appendingPathComponent("external-preferences.stamp")
        )
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = setupComplete
        store.save(settings)
        if let consent {
            store.saveAutomaticScheduleConsent(consent)
        }
        try store.prepareScheduleRecovery(queue: MCPRequestQueueStore())
    }

    /// Saves `settings` the way the app does: the schedule through the
    /// journal, everything else through preferences.
    func seed(_ settings: CurfewSettings) throws {
        let current = try store.loadChecked()
        store.save(settings)
        try store.commitSchedule(settings, replacing: current, request: nil, at: Date())
    }

    func cleanup() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}
