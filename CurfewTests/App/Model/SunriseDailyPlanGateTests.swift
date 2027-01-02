@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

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

    @Test("A required daily plan step holds while day_start is holding and unlocks when open")
    func dailyPlanGateHoldsUntilOpen() async throws {
        let model = try makeModel()
        var currentDirective = DocketDirective(
            directiveId: "dir-holding",
            date: "2026-10-19",
            agendaReadiness: "not_generated",
            plan: [],
            posture: "attention_needed",
            reason: "No plan has been committed yet.",
            gates: [
                .init(kind: "day_start", state: "holding", outstandingSteps: ["agenda_reviewed"])
            ]
        )
        var acknowledged: [DocketDirective] = []
        model.sunriseRuntime.fetchSunriseDirective = { .connected(currentDirective) }
        model.sunriseRuntime.acknowledgeSunriseDirective = { acknowledged.append($0) }

        model.updateSunriseSteps([
            SunriseStep(kind: .dailyPlan, isEnabled: true, isRequired: true),
            SunriseStep(kind: .oneThing, isEnabled: true, isRequired: false),
            SunriseStep(kind: .readiness, isEnabled: false, isRequired: false),
            SunriseStep(kind: .lastNightNote, isEnabled: false, isRequired: false)
        ])
        model.prepareSunriseGate(pages: model.currentSunrisePages())
        model.reflectionState.isDaybreakPresented = true
        await model.refreshSunriseDirective()

        #expect(model.currentSunrisePage?.isDailyPlan == true)
        #expect(!model.canAdvanceSunrise)
        model.advanceSunrise()
        #expect(model.sunriseRuntime.pageIndex == 0)

        currentDirective = DocketDirective(
            directiveId: "dir-open",
            date: "2026-10-19",
            agendaReadiness: "ready",
            plan: [.init(title: "Ship brand.md discovery")],
            posture: "on_track",
            reason: "1 block left today.",
            gates: [.init(kind: "day_start", state: "open")]
        )
        await model.refreshSunriseDirective()

        #expect(model.canAdvanceSunrise)
        model.advanceSunrise()
        #expect(model.sunriseRuntime.pageIndex == 1)
        model.advanceSunrise()
        model.stopSunriseDirectivePolling()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(acknowledged.map(\.directiveId) == ["dir-open"])
    }

    @Test("A disconnected or unavailable Docket never traps Sunrise permanently")
    func dailyPlanGateFallbackWhenDisconnected() async throws {
        let model = try makeModel()
        model.sunriseRuntime.fetchSunriseDirective = { .notConnected }
        model.updateSunriseSteps([
            SunriseStep(kind: .dailyPlan, isEnabled: true, isRequired: true)
        ])
        model.prepareSunriseGate(pages: model.currentSunrisePages())
        model.reflectionState.isDaybreakPresented = true
        await model.refreshSunriseDirective()

        #expect(!model.canAdvanceSunrise)
        model.acknowledgeDocketFallback()
        #expect(model.canAdvanceSunrise)
        model.stopSunriseDirectivePolling()
    }
}
