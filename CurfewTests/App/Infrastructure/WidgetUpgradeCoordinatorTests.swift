@testable import Curfew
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
        "Version change re-registers the app bundle, stops stale extensions, reloads, and persists version"
    )
    func versionChangeReconciles() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var registered: [URL] = []
        var terminated: [(String, URL)] = []
        var reloadCount = 0
        let appURL = URL(fileURLWithPath: "/Applications/Curfew.app")
        let coordinator = WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: "258021",
            appBundleURL: appURL,
            appBundleIdentifier: "studio.hypertext.apps.curfew",
            extensionBundleIdentifier: "studio.hypertext.apps.curfew.widget",
            registerBundleURL: { url in
                registered.append(url)
                return noErr
            },
            terminateExtensions: { bundleID, expectedAppURL in
                terminated.append((bundleID, expectedAppURL))
                return 1
            },
            reloadWidgets: { reloadCount += 1 },
            findRegisteredBundles: { _ in [appURL] }
        )

        let report = coordinator.reconcileAfterLaunchIfNeeded()
        #expect(report.reconciled == true)
        #expect(registered == [appURL])
        #expect(terminated.count == 1)
        #expect(terminated.first?.0 == "studio.hypertext.apps.curfew.widget")
        #expect(terminated.first?.1 == appURL)
        #expect(reloadCount == 1)
        #expect(defaults.string(forKey: WidgetUpgradeCoordinator.versionKey) == "258021")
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
            registerBundleURL: { url in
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
            registerBundleURL: { _ in noErr },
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
            registerBundleURL: { _ in noErr },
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
