// Behavior tests for app-level configuration, launch, and coordinator wiring.
//
// Covers: Info.plist assumptions, launch-policy gating (enforcement is
// disarmed in Debug by default), feature-flag defaults, `AppCoordinator`
// start/stop contract, and the `EnforcementSnapshot` read model. Kept
// separate from feature-specific behavior tests so changes to the launch
// or wiring surface can be reviewed in isolation.

import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Security
import Testing

// swiftlint:disable file_length

struct AppConfigurationTests {
    @Test("Host app disables LSUIElement so it launches as a normal app window")
    func hostAppIsWindowed() throws {
        // The direct XCTest runner's main bundle is xctest itself. Resolve the
        // containing test-host app so this checks Curfew's generated plist in
        // both Xcode-hosted and direct test runs.
        var bundleURL = Bundle(for: BundleAnchor.self).bundleURL
        while bundleURL.pathExtension != "app", bundleURL.pathComponents.count > 1 {
            bundleURL.deleteLastPathComponent()
        }
        let appBundle = try #require(Bundle(url: bundleURL))
        let value = appBundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool
        #expect(value == false)
    }

    @Test("Host app owns the native OAuth callback scheme")
    func hostAppOwnsOAuthCallbackScheme() throws {
        let appBundle = try #require(try Bundle(url: hostAppURL()))
        let urlTypes = try #require(
            appBundle.object(forInfoDictionaryKey: "CFBundleURLTypes")
                as? [[String: Any]]
        )
        let ownsCallbackScheme = urlTypes.contains { urlType in
            let schemes = urlType["CFBundleURLSchemes"] as? [String]
            return schemes?
                .contains(DocketOAuthAuthorizationRequest.callbackScheme(for: CurfewFlavor.resolve(
                    environment: [:],
                    bundleIdentifier: appBundle.bundleIdentifier
                ))) == true
        }

        #expect(ownsCallbackScheme)
    }

    @Test("Bundled daemon carries the same Apple signing team as Curfew")
    func bundledDaemonUsesHostSigningIdentity() throws {
        let appURL = try hostAppURL()
        let daemonURL = appURL.appendingPathComponent("Contents/Resources/curfew-daemon")
        let appTeam = try signingTeamIdentifier(at: appURL)
        let daemonTeam = try signingTeamIdentifier(at: daemonURL)

        if let appTeam {
            #expect(!appTeam.isEmpty)
            #expect(daemonTeam == appTeam)
        } else {
            #expect(daemonTeam == nil)
        }
    }

    private final class BundleAnchor {}

    private func hostAppURL() throws -> URL {
        var bundleURL = Bundle(for: BundleAnchor.self).bundleURL
        while bundleURL.pathExtension != "app", bundleURL.pathComponents.count > 1 {
            bundleURL.deleteLastPathComponent()
        }
        return try #require(bundleURL.pathExtension == "app" ? bundleURL : nil)
    }

    private func signingTeamIdentifier(at url: URL) throws -> String? {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(
            url as CFURL,
            SecCSFlags(),
            &staticCode
        )
        #expect(createStatus == errSecSuccess)
        var signingInformation: CFDictionary?
        let informationStatus = try SecCodeCopySigningInformation(
            #require(staticCode),
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &signingInformation
        )
        #expect(informationStatus == errSecSuccess)
        let information = try #require(signingInformation as? [CFString: Any])
        return information[kSecCodeInfoTeamIdentifier] as? String
    }
}

struct LaunchBehaviorTests {
    @Test("Debug launches keep enforcement disarmed unless explicitly enabled")
    func debugLaunchDefaultsToSafeMode() {
        #expect(!CurfewLaunchBehavior.shouldStartEnforcement(environment: [:], isDebugBuild: true))
        #expect(
            CurfewLaunchBehavior.shouldStartEnforcement(
                environment: ["CURFEW_ENABLE_ENFORCEMENT": "1"],
                isDebugBuild: true
            )
        )
        #expect(
            !CurfewLaunchBehavior.shouldStartEnforcement(
                environment: ["CURFEW_SKIP_ENFORCEMENT": "1"],
                isDebugBuild: true
            )
        )
    }

    @Test("Release launches always arm enforcement; CURFEW_SKIP_ENFORCEMENT is Debug-only")
    func releaseLaunchStartsByDefault() {
        #expect(CurfewLaunchBehavior.shouldStartEnforcement(environment: [:], isDebugBuild: false))
        // Release ignores CURFEW_SKIP_ENFORCEMENT — a user-controllable env var
        // must not disable enforcement once the binary has been notarised and
        // distributed. The variable is honored only in Debug builds for local
        // development. CI smoke tests use Debug builds or a dedicated launch
        // argument outside the env-var surface.
        #expect(
            CurfewLaunchBehavior.shouldStartEnforcement(
                environment: ["CURFEW_SKIP_ENFORCEMENT": "1"],
                isDebugBuild: false
            )
        )
        #expect(
            CurfewLaunchBehavior.shouldStartEnforcement(
                environment: ["CURFEW_ENABLE_ENFORCEMENT": "0"],
                isDebugBuild: false
            )
        )
    }
}

struct FeatureFlagTests {
    @Test("Deferred modules remain disabled by default")
    func defaultsAreOff() {
        let flags = FeatureFlags.default
        #expect(!flags.widgetKitEnabled)
        #expect(!flags.cloudSyncEnabled)
        #expect(!flags.mcpServerEnabled)
        #expect(!flags.privilegedHelperEnabled)
        #expect(!flags.calendarEnabled)
    }

    @Test("Default build hides deferred integration panels")
    func deferredPanelsAreHiddenByDefault() {
        #expect(DeferredFeaturePanel.visible(for: .default).isEmpty)
    }

    @Test("v0.1 shipping enables only release-validated integrations")
    func shippingV1ExcludesPreviewIntegrations() {
        let flags = FeatureFlags.shippingV1
        #expect(flags.widgetKitEnabled)
        #expect(!flags.cloudSyncEnabled)
        #expect(flags.mcpServerEnabled)
        #expect(flags.privilegedHelperEnabled)
        #expect(!flags.calendarEnabled)
    }

    @Test("Resolution returns default when RELEASE_FEATURES is absent")
    func resolveWithoutReleaseFeatures() {
        #expect(
            FeatureFlags.resolve(releaseFeaturesEnabled: false, environment: [:])
                == .default
        )
    }

    @Test("Resolution returns shipping when RELEASE_FEATURES is present")
    func resolveWithReleaseFeatures() {
        #expect(
            FeatureFlags.resolve(
                releaseFeaturesEnabled: true,
                stagingFeaturesEnabled: false,
                environment: [:]
            )
                == .shippingV1
        )
    }

    @Test("Staging exposes the complete remote-control acceptance surface")
    func resolveWithStagingFeatures() {
        #expect(
            FeatureFlags.resolve(
                releaseFeaturesEnabled: false,
                stagingFeaturesEnabled: true,
                environment: [:]
            ) == .shippingV1
        )
    }

    @Test("Conservative-flags escape hatch forces default even under RELEASE_FEATURES")
    func conservativeEscapeHatchForcesDefault() {
        #expect(
            FeatureFlags.resolve(
                releaseFeaturesEnabled: true,
                environment: ["CURFEW_CONSERVATIVE_FLAGS": "1"]
            ) == .default
        )
        // A non-"1" value does not trip the escape hatch.
        #expect(
            FeatureFlags.resolve(
                releaseFeaturesEnabled: true,
                environment: ["CURFEW_CONSERVATIVE_FLAGS": "0"]
            ) == .shippingV1
        )
        #expect(
            FeatureFlags.resolve(
                releaseFeaturesEnabled: false,
                stagingFeaturesEnabled: true,
                environment: ["CURFEW_CONSERVATIVE_FLAGS": "1"]
            ) == .default
        )
    }

    @Test("Commitments stay off in every build until a developer opts in")
    func commitmentsAreOptIn() {
        #expect(!FeatureFlags.default.commitmentsEnabled)
        #expect(!FeatureFlags.shippingV1.commitmentsEnabled)
        for release in [false, true] {
            #expect(!FeatureFlags.resolve(releaseFeaturesEnabled: release, environment: [:])
                .commitmentsEnabled)
            let optedIn = FeatureFlags.resolve(
                releaseFeaturesEnabled: release,
                environment: ["CURFEW_COMMITMENTS": "1"]
            )
            #expect(optedIn.commitmentsEnabled)
        }
        #expect(!FeatureFlags.resolve(
            releaseFeaturesEnabled: true,
            environment: ["CURFEW_COMMITMENTS": "1", "CURFEW_CONSERVATIVE_FLAGS": "1"]
        ).commitmentsEnabled)
    }

    @Test("Resolved matches the build's acceptance surface")
    func resolvedMatchesBuild() {
        #if RELEASE_FEATURES || CURFEW_STAGING
            #expect(FeatureFlags.resolved == .shippingV1)
        #else
            // The ordinary Debug test host defines neither RELEASE_FEATURES
            // nor CURFEW_STAGING, so deferred modules remain safely off.
            #expect(FeatureFlags.resolved == .default)
        #endif
    }
}

struct WidgetIdentityTests {
    @Test("Widget timeline reloads use the flavor's extension kind identifier")
    func kindMatchesWidgetExtension() {
        // Flavor-suffixed so a dev build's timelines stay distinct from
        // production; the app and the widget extension derive the same value.
        // The Debug/dev test host resolves the `.dev` variant.
        #expect(CurfewWidgetIdentity.kind.hasSuffix(".widget"))
        #expect(
            CurfewWidgetIdentity.kind
                == "studio.hypertext.curfew\(CurfewFlavor.current.storageIdentifierSuffix).widget"
        )
    }
}

@MainActor
struct AppCoordinatorTests {
    @Test("Coordinator starts enforcement when launch policy allows and setup is complete")
    func startsEnforcement() {
        let suiteName = "CurfewSettingsStoreTests.AppCoordinator.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Unable to create isolated UserDefaults suite.")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        store.save(settings)

        let model = CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting()
        )

        let coordinator = AppCoordinator()
        coordinator.handleInitialLaunch(
            model: model,
            shouldStartEnforcement: true
        )

        #expect(model.isEnforcementRunning)
        // Setup is complete, so launch does not reopen it.
        #expect((model.appRouter as? AppRouterSpy)?.openedWindows.isEmpty == true)
    }

    @Test("Coordinator keeps enforcement disarmed when launch policy disables start")
    func doesNotStartWhenDisallowed() {
        let suiteName = "CurfewSettingsStoreTests.AppCoordinator.NoStart.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            Issue.record("Unable to create isolated UserDefaults suite.")
            return
        }
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = CurfewSettingsStore(defaults: defaults)
        var settings = CurfewSettings.default
        settings.hasCompletedInitialSetup = true
        store.save(settings)

        let model = CurfewAppModel(
            settingsStore: store,
            appRouter: AppRouterSpy(),
            flavor: .production,
            activityRecorder: NullActivityRecording(),
            lockoutDeadlineStore: .ephemeralForTesting()
        )

        let coordinator = AppCoordinator()
        coordinator.handleInitialLaunch(
            model: model,
            shouldStartEnforcement: false
        )

        #expect(!model.isEnforcementRunning)
    }
}

@MainActor
struct EnforcementSnapshotTests {
    @Test("Snapshot reflects warning-phase state and extension copy")
    func warningSnapshot() {
        let model = makeTestAppModel()

        model.state = CurfewEvaluation(
            phase: .warning,
            warningStage: .fifteenMinutes,
            minutesRemaining: 15,
            canRequestExtension: true,
            lockDate: Date(timeIntervalSince1970: 1_700_000_000),
            unlockDate: Date(timeIntervalSince1970: 1_700_003_600)
        )
        _ = model.extensionTracker.requestExtension(at: model.currentTime)
        model.settings.extensionDurationMinutes = 20

        let snapshot = model.snapshot

        #expect(snapshot.phase == .warning)
        #expect(snapshot.symbolName == "exclamationmark.triangle")
        #expect(snapshot.statusLine == "Curfew in 15 minutes")
        #expect(snapshot.timeRemainingText == "0:15")
        #expect(snapshot.canRequestExtension)
        #expect(snapshot.extensionsRemaining == 2)
        #expect(snapshot.extensionRequestTitle == "20 more minutes")
        #expect(snapshot.scheduleWindowText.contains("->"))
    }

    @Test("Snapshot shows idle messaging when no schedule window is active")
    func dayOffSnapshot() {
        let model = makeTestAppModel()

        model.state = CurfewEvaluation(
            phase: .dayOff,
            warningStage: .none,
            minutesRemaining: .max,
            canRequestExtension: false,
            lockDate: nil,
            unlockDate: nil
        )

        let snapshot = model.snapshot

        #expect(snapshot.phase == .dayOff)
        #expect(snapshot.symbolName == "moon.zzz")
        #expect(snapshot.timeRemainingText == "—")
        #expect(snapshot.scheduleWindowText == "No enforcement window is active today.")
        #expect(!snapshot.canRequestExtension)
    }
}

struct MainWorkspaceSectionTests {
    @Test("Main workspace navigation is Today, Schedule, and Journal")
    func sectionSet() {
        #expect(MainWorkspaceSection.allCases == [.today, .schedule, .journal])
    }
}

struct SettingsSectionTests {
    @Test("Settings uses task-based navigation while retaining stored identifiers")
    func sectionSet() {
        #expect(SettingsSection.allCases.map(\.title) == [
            "Protection", "Warnings and limits", "Rest screen", "Shutdown", "Sunrise",
            "Work blocks", "Commitments", "Protected work", "Presence",
            "Account", "Integrations", "Advanced", "About"
        ])
        #expect(SettingsSection.enforcement.rawValue == "enforcement")
        #expect(SettingsSection.integrations.rawValue == "integrations")
        // Every page must be reachable from the sidebar, exactly once and in order.
        #expect(SettingsSection.sidebarGroups.flatMap(\.sections) == SettingsSection.allCases)
    }

    @Test("The sidebar groups pages by when they apply: tonight, mornings, then work")
    func sidebarGroupsAreTitled() {
        #expect(SettingsSection.sidebarGroups.map(\.title) == [
            "Tonight", "Mornings", "Work", nil, nil
        ])
        #expect(SettingsSection.sidebarGroups[0].sections
            == [.general, .enforcement, .restScreen, .shutdown])
        #expect(SettingsSection.sidebarGroups[2].sections
            == [.workBlocks, .commitments, .protectedWork, .presence])
    }

    @Test("Commitments appear in the sidebar only when the build enables them")
    func commitmentsFollowTheFlag() {
        var flags = FeatureFlags.default
        #expect(!SettingsSection.sidebarGroups(for: flags).flatMap(\.sections)
            .contains(.commitments))
        #expect(SettingsSection.sidebarGroups(for: flags).flatMap(\.sections) ==
            SettingsSection.allCases.filter { $0 != .commitments })
        flags.commitmentsEnabled = true
        #expect(SettingsSection.sidebarGroups(for: flags).flatMap(\.sections) ==
            SettingsSection.allCases)
    }
}

struct ShutdownSupportTests {
    @Test("Current build only shows auto-shutdown when Apple Events entitlement is present")
    func shutdownAvailabilityMatchesEntitlements() throws {
        // Match the host app by its actual running bundle id — `…curfew` in
        // production, `…curfew.dev` in a development build — rather than a
        // hardcoded literal, so the flavor split doesn't break the assertion.
        let appBundle = try #require(Bundle.allBundles
            .first(where: { $0.bundleIdentifier == Bundle.main.bundleIdentifier }))

        #expect(ShutdownSupport.isAvailable(in: appBundle) == false)
    }
}
