@testable import Curfew
import CurfewKit
import Foundation
import Testing

@MainActor
struct StackedScheduleEditTests {
    @Test("Approving one-day requests in a row keeps every day's change")
    func stackedRequestsAccumulate() throws {
        try withModel { model, _ in
            for weekday in ["saturday", "sunday"] {
                let request = MCPPendingRequest(
                    tool: .setSchedule,
                    argumentsJSON: #"{"weekday":"\#(weekday)","lock_time":"22:00","is_day_off":false}"#,
                    requestedAt: model.currentTime
                )
                try model.mcpRequestQueueStore.append(request)
                model.approveMCPRequest(request)
            }
            let proposed = try #require(model.settings.pendingScheduleChange?.proposedSchedule)
            #expect(!proposed.rule(for: .saturday).isDayOff)
            #expect(!proposed.rule(for: .sunday).isDayOff)
            #expect(model.settings.schedule.rule(for: .saturday).isDayOff)
        }
    }

    @Test("A schedule saved by curfew-ctl is adopted before the app's next edit")
    func adoptsExternalEdit() throws {
        try withModel { model, outside in
            let loaded = try outside.loadChecked()
            let edited = ScheduleEdit.propose(
                on: loaded, automaticScheduleEnabled: true,
                policy: SchedulePolicyEngine(), now: model.currentTime
            ) { $0.rules[.saturday]?.isDayOff = false }
            try outside.commitSchedule(
                edited,
                replacing: loaded,
                request: nil,
                at: model.currentTime
            )

            model.adoptExternalScheduleIfNeeded()
            #expect(model.settings.pendingScheduleChange == edited.pendingScheduleChange)

            #expect(model.queueScheduleUpdate(ScheduleEdit.base(of: model.settings)))
            #expect(model.schedulePersistenceError == nil)
        }
    }

    private func withModel(_ body: (CurfewAppModel, CurfewSettingsStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let suite = "CurfewStackedSchedule.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recordURL = directory.appendingPathComponent("schedule.json")
        let queueStore = MCPRequestQueueStore(
            recordURL: directory
                .appendingPathComponent("queue.json")
        )
        let seed = CurfewSettingsStore(defaults: defaults, scheduleRecordURL: recordURL)
        var value = CurfewSettings.default
        value.hasCompletedInitialSetup = true
        value.mcpEnabled = true
        value.schedule = .standardNineToFive
        seed.save(value)
        seed.saveAutomaticScheduleConsent(true)
        try seed.prepareScheduleRecovery(queue: queueStore)
        let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        try EnforcementRuntimeStateStore(
            recordURL: directory
                .appendingPathComponent("runtime.json")
        )
        .save(EnforcementRuntimeState(
            dayToken: CurfewAppModel.dayToken(for: now), mcpReceiptTrackingStartedAt: now
        ))
        let model = CurfewAppModel(
            settingsStore: CurfewSettingsStore(defaults: defaults, scheduleRecordURL: recordURL),
            appRouter: AppRouterSpy(),
            activityRecorder: NullActivityRecording(),
            mcpRequestQueueStore: queueStore,
            lockoutDeadlineStore: .ephemeralForTesting(),
            runtimeStateStore: EnforcementRuntimeStateStore(
                recordURL: directory.appendingPathComponent("runtime.json")
            ),
            runtimeNow: now
        )
        model.aiConsentPolicy = .queue
        try body(model, CurfewSettingsStore(defaults: defaults, scheduleRecordURL: recordURL))
    }
}
