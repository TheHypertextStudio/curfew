#if DEBUG
    import AppKit
    @testable import Curfew
    import SwiftUI
    import XCTest

    extension DestinationSnapshotTests {
        func testRenderSettingsCategories() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            for section in SettingsSection.allCases {
                try renderHosted(
                    SettingsView(initialSection: section).environmentObject(model),
                    named: "settings-\(section.id)", width: 900, height: 680, to: directory
                )
            }
            try renderHosted(
                SettingsView(initialSection: .protectedWork).environmentObject(model),
                named: "settings-protected-work-compact", width: 760, height: 580, to: directory
            )
        }

        func testRenderSettingsDetailsAndDarkAppearance() throws {
            let directory = try Self.snapshotsDirectory()
            let model = Self.demoModel()
            model.settings.presence.cameraEnabled = true
            model.settings.presence.warnsWhenDistracted = true
            for section in [SettingsSection.enforcement, .protectedWork, .presence] {
                try renderHosted(
                    SettingsView(initialSection: section, expandedDetails: true)
                        .environmentObject(model),
                    named: "settings-\(section.id)-expanded", width: 900, height: 680, to: directory
                )
                try renderHosted(
                    SettingsView(initialSection: section).environmentObject(model),
                    named: "settings-\(section.id)-dark", width: 760, height: 580,
                    appearance: .darkAqua, to: directory
                )
            }
            model.settings.presence.warnsWhenDistracted = false
            try renderHosted(
                SettingsView(initialSection: .presence).environmentObject(model),
                named: "settings-presence-reminders-off", width: 760, height: 580, to: directory
            )
            XCTAssertFalse(model.isPresenceCameraLive)
        }

        func testRenderShippingSettingsIntegrations() throws {
            let directory = try Self.snapshotsDirectory()
            let suite = "CurfewSettingsSnapshot-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = CurfewSettingsStore(defaults: defaults)
            store.save(DemoFixture.demoSettings())
            let model = CurfewAppModel(
                settingsStore: store,
                appRouter: AppRouterSpy(),
                gettingStartedPresenter: GettingStartedPresenterSpy(),
                featureFlags: .shipping,
                activityRecorder: NullActivityRecording(),
                lockoutDeadlineStore: ModelTestSupport.lockoutDeadlineStore()
            )
            try renderHosted(
                SettingsView(initialSection: .integrations).environmentObject(model),
                named: "settings-shipping-integrations", width: 900, height: 680, to: directory
            )
        }
    }
#endif
