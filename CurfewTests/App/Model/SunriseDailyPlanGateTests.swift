@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

private actor FakeSunrisePlanGateProvider: SunrisePlanGateProviding {
    nonisolated let providerID = "fake-planner"
    nonisolated let displayName = "Fake Planner"

    private var status: SunrisePlanGateStatus
    private var acknowledged: [SunrisePlanGateCompletion] = []

    init(status: SunrisePlanGateStatus) {
        self.status = status
    }

    func setStatus(_ newStatus: SunrisePlanGateStatus) {
        status = newStatus
    }

    func checkGate(at _: Date) async -> SunrisePlanGateStatus {
        status
    }

    func acknowledgeCompletion(_ completion: SunrisePlanGateCompletion, at _: Date) async {
        acknowledged.append(completion)
    }

    func acknowledgedIDs() -> [String] {
        acknowledged.map(\.gateID)
    }
}

@MainActor
struct SunriseDailyPlanGateTests {
    private func makeModel(now: Date = SunriseGateTests.localDate(19, 9)) throws -> CurfewAppModel {
        let suite = "SunriseDailyPlanGateTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.schedule = .tenToSix
        settings.hasCompletedInitialSetup = true
        store.save(settings)
        store.saveAutomaticScheduleConsent(true)
        return CurfewAppModel(
            settingsStore: store, appRouter: AppRouterSpy(), flavor: .production,
            featureFlags: FeatureFlags(
                widgetKitEnabled: false, cloudSyncEnabled: false, mcpServerEnabled: false,
                privilegedHelperEnabled: false, calendarEnabled: false
            ),
            activityRecorder: NullActivityRecording(),
            reflectionState: ReflectionRuntimeState(recorder: MemoryReflections()),
            licenseGate: LicenseGate(defaults: defaults),
            lockoutDeadlineStore: .ephemeralForTesting(),
            accountWakeLedgerStore: AccountWakeLedgerStore(
                recordURL: FileManager.default
                    .temporaryDirectory.appendingPathComponent("sunrise-plan-\(UUID()).json")
            ),
            runtimeNow: now,
            enforcementClock: { now }
        )
    }

    @Test("A required daily plan step holds while holding and unlocks and acknowledges when open")
    func dailyPlanGateHoldsUntilOpen() async throws {
        let model = try makeModel()
        let provider = FakeSunrisePlanGateProvider(
            status: .resolved(SunrisePlanGateSnapshot(
                gateID: "gate-holding",
                providerName: "Planner",
                state: .holding,
                summary: "No plan has been committed yet."
            ))
        )
        model.sunriseRuntime.planGateProvider = provider

        model.updateSunriseSteps([
            SunriseStep(kind: .dailyPlan, isEnabled: true, isRequired: true),
            SunriseStep(kind: .oneThing, isEnabled: true, isRequired: false),
            SunriseStep(kind: .readiness, isEnabled: false, isRequired: false),
            SunriseStep(kind: .lastNightNote, isEnabled: false, isRequired: false)
        ])
        model.prepareSunriseGate(pages: model.currentSunrisePages())
        model.reflectionState.isDaybreakPresented = true
        await model.refreshSunrisePlanGate()

        #expect(model.currentSunrisePage?.isDailyPlan == true)
        #expect(!model.canAdvanceSunrise)
        model.advanceSunrise()
        #expect(model.sunriseRuntime.pageIndex == 0)

        await provider.setStatus(.resolved(SunrisePlanGateSnapshot(
            gateID: "gate-open",
            providerName: "Planner",
            state: .open,
            summary: "1 block left today.",
            items: [.init(title: "Ship product independence standard")]
        )))
        await model.refreshSunrisePlanGate()

        #expect(model.canAdvanceSunrise)
        model.advanceSunrise()
        #expect(model.sunriseRuntime.pageIndex == 1)
        model.advanceSunrise()
        model.stopSunrisePlanGatePolling()
        try? await Task.sleep(for: .milliseconds(20))
        let acks = await provider.acknowledgedIDs()
        #expect(acks == ["gate-open"])
    }

    @Test("An unconfigured or unavailable provider never traps Sunrise permanently")
    func dailyPlanGateFallbackWhenUnconfigured() async throws {
        let model = try makeModel()
        model.sunriseRuntime.planGateProvider = FakeSunrisePlanGateProvider(status: .unconfigured)
        model.updateSunriseSteps([
            SunriseStep(kind: .dailyPlan, isEnabled: true, isRequired: true)
        ])
        model.prepareSunriseGate(pages: model.currentSunrisePages())
        model.reflectionState.isDaybreakPresented = true
        await model.refreshSunrisePlanGate()

        #expect(!model.canAdvanceSunrise)
        model.acknowledgePlanGateFallback()
        #expect(model.canAdvanceSunrise)
        model.stopSunrisePlanGatePolling()
    }

    @Test("An optional daily plan page can be skipped even without a prompt")
    func optionalDailyPlanCanBeSkipped() async throws {
        let model = try makeModel()
        model.sunriseRuntime.planGateProvider = FakeSunrisePlanGateProvider(
            status: .resolved(SunrisePlanGateSnapshot(
                gateID: "gate-hold",
                providerName: "Planner",
                state: .holding
            ))
        )
        model.updateSunriseSteps([
            SunriseStep(kind: .dailyPlan, isEnabled: true, isRequired: false),
            SunriseStep(kind: .oneThing, isEnabled: true, isRequired: false),
            SunriseStep(kind: .readiness, isEnabled: false, isRequired: false),
            SunriseStep(kind: .lastNightNote, isEnabled: false, isRequired: false)
        ])
        model.prepareSunriseGate(pages: model.currentSunrisePages())
        model.reflectionState.isDaybreakPresented = true
        await model.refreshSunrisePlanGate()

        #expect(model.canSkipSunrisePage)
        model.skipSunrisePage()
        #expect(model.sunriseRuntime.pageIndex == 1)
        model.stopSunrisePlanGatePolling()
    }

    @Test("Plugin provider handles unconfigured, open, and acknowledge")
    func pluginProviderLifecycle() async throws {
        let temp = try makeTempPluginDirectory(id: "planner", name: "Planner", supportsAck: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let emptyDir = temp.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        #expect(await SunrisePlanGatePluginProvider(directory: emptyDir)
            .checkGate(at: Date()) == .unconfigured)

        let recorder = ActionRecorder()
        let openJSON = """
        {
          "schemaVersion": "sunrise-gate/1",
          "gateID": "g-1",
          "providerName": "Planner",
          "state": "open",
          "items": [{ "title": "Write docs" }]
        }
        """
        let provider = SunrisePlanGatePluginProvider(
            directory: temp,
            runner: .init { _, _, action, _ in
                await recorder.record(action)
                return Data(openJSON.utf8)
            }
        )
        let status = await provider.checkGate(at: Date(timeIntervalSince1970: 1_800_000_000))
        guard case .resolved(let snapshot) = status else {
            Issue.record("Expected resolved snapshot, got \(status)")
            return
        }
        #expect(snapshot.isOpen)
        #expect(snapshot.items.map(\.title) == ["Write docs"])

        await provider.acknowledgeCompletion(
            SunrisePlanGateCompletion(gateID: "g-1", completedAt: Date()),
            at: Date()
        )
        #expect(await recorder.actions() == ["check", "acknowledge"])
    }

    @Test("Plugin provider reports malformed output as unavailable")
    func pluginProviderMalformedOutput() async throws {
        let temp = try makeTempPluginDirectory(id: "planner", name: "Planner", supportsAck: false)
        defer { try? FileManager.default.removeItem(at: temp) }

        let badProvider = SunrisePlanGatePluginProvider(
            directory: temp,
            runner: .init { _, _, _, _ in Data("not-json".utf8) }
        )
        let badStatus = await badProvider.checkGate(at: Date())
        guard case .unavailable = badStatus else {
            Issue.record("Expected unavailable status, got \(badStatus)")
            return
        }
    }

    private func makeTempPluginDirectory(
        id: String,
        name: String,
        supportsAck: Bool
    ) throws -> URL {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("plan-gate-provider-\(UUID().uuidString)", isDirectory: true)
        let pluginDir = temp.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: pluginDir, withIntermediateDirectories: true)
        let manifest = """
        {
          "schemaVersion": "sunrise-gate-plugin/1",
          "id": "\(id)",
          "name": "\(name)",
          "command": "./gate.sh",
          "supportsAcknowledge": \(supportsAck)
        }
        """
        try Data(manifest.utf8).write(to: pluginDir.appendingPathComponent("plugin.json"))
        return temp
    }
}

private actor ActionRecorder {
    private var values: [String] = []
    func record(_ value: String) { values.append(value) }
    func actions() -> [String] { values }
}
