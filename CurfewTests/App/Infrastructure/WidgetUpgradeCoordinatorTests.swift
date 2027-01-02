@testable import Curfew
import CurfewKit
import Darwin
import Foundation
import Testing

@MainActor
struct WidgetUpgradeCoordinatorTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "WidgetUpgradeCoordinatorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    @Test(
        "Version change stops stale extensions before registering the appex, reloads, and persists version"
    )
    func versionChangeReconciles() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var events: [String] = []
        var registered: [URL] = []
        var terminated: [(String, URL)] = []
        var reloadCount = 0
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let expectedExtensionURL = appURL
            .appendingPathComponent("Contents/PlugIns/CurfewWidget.appex")
            .standardizedFileURL
        let coordinator = WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: "258025",
            appBundleURL: appURL,
            appBundleIdentifier: "studio.hypertext.apps.curfew",
            extensionBundleIdentifier: "studio.hypertext.apps.curfew.widget",
            registerExtension: { url in
                events.append("register")
                registered.append(url)
                return noErr
            },
            terminateExtensions: { bundleID, expectedAppURL in
                events.append("terminate")
                terminated.append((bundleID, expectedAppURL))
                return 1
            },
            reloadWidgets: {
                events.append("reload")
                reloadCount += 1
            },
            findRegisteredBundles: { _ in [appURL] }
        )

        let report = coordinator.reconcileAfterLaunchIfNeeded()
        #expect(report.reconciled == true)
        #expect(events == ["terminate", "register", "reload"])
        #expect(registered == [expectedExtensionURL])
        #expect(terminated.count == 1)
        #expect(terminated.first?.0 == "studio.hypertext.apps.curfew.widget")
        #expect(terminated.first?.1 == appURL)
        #expect(reloadCount == 1)
        #expect(defaults.string(forKey: WidgetUpgradeCoordinator.versionKey) == "258025")
    }

    @Test("Same version without duplicate bundles skips re-registration and reload")
    func sameVersionSkipsWork() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("258021", forKey: WidgetUpgradeCoordinator.versionKey)

        var registered: [URL] = []
        var terminated = 0
        var reloads = 0
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let coordinator = WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: "258021",
            appBundleURL: appURL,
            appBundleIdentifier: "studio.hypertext.apps.curfew",
            extensionBundleIdentifier: "studio.hypertext.apps.curfew.widget",
            registerExtension: { url in
                registered.append(url)
                return noErr
            },
            terminateExtensions: { _, _ in
                terminated += 1
                return 0
            },
            reloadWidgets: { reloads += 1 },
            findRegisteredBundles: { _ in [appURL] }
        )

        let report = coordinator.reconcileAfterLaunchIfNeeded()
        #expect(report.reconciled == false)
        #expect(registered.isEmpty)
        #expect(terminated == 0)
        #expect(reloads == 0)
        #expect(report.duplicateBundlePaths.isEmpty)
    }

    @Test("Duplicate LaunchServices registrations are reported in diagnostics")
    func duplicateBundlesReported() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("258021", forKey: WidgetUpgradeCoordinator.versionKey)

        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let staleURL = URL(fileURLWithPath: "/Applications/.Curfew-backup.app")
        let coordinator = WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: "258021",
            appBundleURL: appURL,
            appBundleIdentifier: "studio.hypertext.apps.curfew",
            extensionBundleIdentifier: "studio.hypertext.apps.curfew.widget",
            registerExtension: { _ in noErr },
            terminateExtensions: { _, _ in 0 },
            reloadWidgets: {},
            findRegisteredBundles: { _ in [appURL, staleURL] }
        )

        let report = coordinator.reconcileAfterLaunchIfNeeded()
        #expect(report.duplicateBundlePaths == [staleURL.path])
    }

    @Test("Preparing for an in-place update stops the resident widget extension")
    func prepareForUpdateStopsExtension() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var terminated = 0
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let coordinator = WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: "258021",
            appBundleURL: appURL,
            appBundleIdentifier: "studio.hypertext.apps.curfew",
            extensionBundleIdentifier: "studio.hypertext.apps.curfew.widget",
            registerExtension: { _ in noErr },
            terminateExtensions: { _, _ in
                terminated += 1
                return 1
            },
            reloadWidgets: {},
            findRegisteredBundles: { _ in [appURL] }
        )

        #expect(coordinator.prepareForInPlaceUpdate() == 1)
        #expect(terminated == 1)
    }

    @Test("Matches extension via LaunchArguments when executable path is unavailable or moved")
    func matchesExtensionViaLaunchArgumentsWhenPathUnavailable() throws {
        let payload = try JSONSerialization.data(
            withJSONObject: [
                "type": 1,
                "serviceName": "studio.hypertext.apps.curfew.widget",
                "enhancedSecurity": false
            ]
        ).base64EncodedString()
        let widgetSuffix = "/Contents/PlugIns/CurfewWidget.appex/Contents/MacOS/CurfewWidget"
        let launchArgs = [
            "/Applications/Curfew.app" + widgetSuffix,
            "-BSServiceDomains",
            "{\"XPCService\":{\"Services\":{\"MainService\":{}}}}",
            "-LaunchArguments",
            payload
        ]
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")

        #expect(matches(
            path: nil,
            args: launchArgs,
            id: "studio.hypertext.apps.curfew.widget",
            appURL: appURL
        ))
        #expect(!matches(
            path: nil,
            args: launchArgs,
            id: "studio.hypertext.apps.curfew.dev.widget",
            appURL: appURL
        ))
        let movedPath = "/var/folders/tmp/Curfew.app" + widgetSuffix
        #expect(matches(
            path: movedPath,
            args: launchArgs,
            id: "studio.hypertext.apps.curfew.widget",
            appURL: appURL
        ))
    }

    @Test(
        "Falls back to executable path when LaunchArguments are absent and ignores unrelated processes"
    )
    func matchesExtensionPathFallbackAndRejectsUnrelated() {
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let widgetPath = "/Applications/Curfew.app/Contents/PlugIns/CurfewWidget.appex/Contents/MacOS/CurfewWidget"
        #expect(matches(
            path: widgetPath,
            args: [],
            id: "studio.hypertext.apps.curfew.widget",
            appURL: appURL
        ))
        #expect(!matches(
            path: "/usr/bin/true",
            args: ["/usr/bin/true"],
            id: "studio.hypertext.apps.curfew.widget",
            appURL: appURL
        ))
    }

    private func matches(path: String?, args: [String], id: String, appURL: URL) -> Bool {
        WidgetUpgradeCoordinator.matchesWidgetExtensionProcess(
            executablePath: path,
            arguments: args,
            extensionBundleIdentifier: id,
            expectedAppURL: appURL,
            bundleIdentifierForAppexPath: { _ in nil }
        )
    }

    @Test(
        "terminatePIDs sends SIGTERM only when process exits, and escalates to SIGKILL when suspended"
    )
    func terminatePIDsEscalatesToSIGKILLWhenProcessRemainsAlive() {
        var responsiveSignals: [Int32] = []
        var responsiveAlive = true
        let responsiveCount = WidgetUpgradeCoordinator.terminatePIDs(
            [101],
            sendSignal: { _, sig in
                responsiveSignals.append(sig)
                if sig == SIGTERM {
                    responsiveAlive = false
                }
                return 0
            },
            isProcessAlive: { _ in responsiveAlive },
            sleepMicroseconds: { _ in }
        )
        #expect(responsiveCount == 1)
        #expect(responsiveSignals == [SIGTERM])

        var suspendedSignals: [Int32] = []
        var suspendedAlive = true
        let suspendedCount = WidgetUpgradeCoordinator.terminatePIDs(
            [202],
            sendSignal: { _, sig in
                suspendedSignals.append(sig)
                if sig == SIGKILL {
                    suspendedAlive = false
                }
                return 0
            },
            isProcessAlive: { _ in suspendedAlive },
            sleepMicroseconds: { _ in }
        )
        #expect(suspendedCount == 1)
        #expect(suspendedSignals == [SIGTERM, SIGKILL])
    }

    @Test("Live reload includes both primary and more-time Control Center controls")
    func liveReloadCoversWidgetAndBothControls() {
        #expect(
            WidgetUpgradeCoordinator.controlKindsToReload == [
                CurfewWidgetIdentity.controlKind,
                CurfewWidgetIdentity.moreTimeControlKind
            ]
        )
    }

    @Test("CurfewUpdater forwards Sparkle relaunch hook to prepareForInPlaceUpdate")
    func updaterForwardsRelaunchHook() {
        var prepared = 0
        let delegate = CurfewUpdaterDelegate {
            prepared += 1
        }
        delegate.handleWillRelaunch()
        #expect(prepared == 1)
    }
}
