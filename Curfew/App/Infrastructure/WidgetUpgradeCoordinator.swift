import AppKit
import CoreServices
import CurfewKit
import Darwin
import Foundation
import OSLog
import WidgetKit

private let widgetUpgradeLogger = Logger(
    subsystem: "studio.hypertext.curfew",
    category: "widget-upgrade"
)

/// Summary of a launch-time widget registration reconciliation pass.
struct WidgetUpgradeReport: Equatable {
    let reconciled: Bool
    let registrationStatus: OSStatus
    let terminatedExtensionCount: Int
    let duplicateBundlePaths: [String]
}

/// Coordinates widget extension handoff across in-place app updates and
/// reports duplicate LaunchServices registrations that can wedge `chronod`
/// into `bundleStubNotSupported` version mismatches or poisoned descriptors.
@MainActor
final class WidgetUpgradeCoordinator {
    static let versionKey = "curfew.widget.lastReconciledBundleVersion.v1"
    static let controlKindsToReload = [
        CurfewWidgetIdentity.controlKind,
        CurfewWidgetIdentity.moreTimeControlKind
    ]

    private let defaults: UserDefaults
    private let currentBundleVersion: String
    private let appBundleURL: URL
    private let extensionBundleURL: URL
    private let appBundleIdentifier: String
    private let extensionBundleIdentifier: String
    private let registerExtension: (URL) -> OSStatus
    private let terminateExtensions: (String, URL) -> Int
    private let reloadWidgets: () -> Void
    private let findRegisteredBundles: (String) -> [URL]

    init(
        defaults: UserDefaults,
        currentBundleVersion: String,
        appBundleURL: URL,
        extensionBundleURL: URL? = nil,
        appBundleIdentifier: String,
        extensionBundleIdentifier: String,
        registerExtension: @escaping (URL) -> OSStatus,
        terminateExtensions: @escaping (String, URL) -> Int,
        reloadWidgets: @escaping () -> Void,
        findRegisteredBundles: @escaping (String) -> [URL]
    ) {
        self.defaults = defaults
        self.currentBundleVersion = currentBundleVersion
        self.appBundleURL = appBundleURL
        self.extensionBundleURL = (extensionBundleURL ?? appBundleURL.appendingPathComponent(
            "Contents/PlugIns/CurfewWidget.appex"
        )).standardizedFileURL
        self.appBundleIdentifier = appBundleIdentifier
        self.extensionBundleIdentifier = extensionBundleIdentifier
        self.registerExtension = registerExtension
        self.terminateExtensions = terminateExtensions
        self.reloadWidgets = reloadWidgets
        self.findRegisteredBundles = findRegisteredBundles
    }

    static func live(defaults: UserDefaults = SharedPaths.preferences) -> WidgetUpgradeCoordinator {
        let appURL = Bundle.main.bundleURL.standardizedFileURL
        let appID = Bundle.main.bundleIdentifier ?? CurfewFlavor.current.bundleIdentifier
        let version = (Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String) ?? "0"
        return WidgetUpgradeCoordinator(
            defaults: defaults,
            currentBundleVersion: version,
            appBundleURL: appURL,
            appBundleIdentifier: appID,
            extensionBundleIdentifier: "\(appID).widget",
            registerExtension: { extensionURL in
                registerWidgetExtension(at: extensionURL)
            },
            terminateExtensions: { bundleID, expectedAppURL in
                terminateResidentWidgetExtensions(
                    extensionBundleIdentifier: bundleID,
                    expectedAppURL: expectedAppURL
                )
            },
            reloadWidgets: {
                WidgetCenter.shared.reloadTimelines(ofKind: CurfewWidgetIdentity.kind)
                for controlKind in controlKindsToReload {
                    ControlCenter.shared.reloadControls(ofKind: controlKind)
                }
            },
            findRegisteredBundles: { bundleID in
                NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
                    .map(\.standardizedFileURL)
            }
        )
    }

    /// Stops stale widget extension processes before registering the embedded
    /// `.appex` via `pluginkit -a`, then requests fresh widget and Control
    /// Center reloads whenever the running bundle version changed since last
    /// launch.
    @discardableResult
    func reconcileAfterLaunchIfNeeded() -> WidgetUpgradeReport {
        let duplicates = duplicateBundlePaths()
        if !duplicates.isEmpty {
            let joined = duplicates.joined(separator: ", ")
            widgetUpgradeLogger.warning(
                "duplicate Curfew bundles registered in LaunchServices: \(joined, privacy: .public)"
            )
        }

        let previousVersion = defaults.string(forKey: Self.versionKey)
        guard previousVersion != currentBundleVersion else {
            return WidgetUpgradeReport(
                reconciled: false,
                registrationStatus: noErr,
                terminatedExtensionCount: 0,
                duplicateBundlePaths: duplicates
            )
        }

        // Terminate resident pre-upgrade extensions before waking chronod via
        // registration so a suspended old binary cannot answer getAllDescriptors
        // and poison the cache under the new bundle version.
        let terminated = terminateExtensions(extensionBundleIdentifier, appBundleURL)
        let status = registerExtension(extensionBundleURL)
        if status != noErr {
            widgetUpgradeLogger.error(
                "pluginkit -a failed for \(self.extensionBundleURL.path, privacy: .public): \(status)"
            )
        }
        reloadWidgets()
        defaults.set(currentBundleVersion, forKey: Self.versionKey)
        let version = currentBundleVersion
        widgetUpgradeLogger.notice(
            "reconciled widget extension for version \(version, privacy: .public) (stopped \(terminated))"
        )
        return WidgetUpgradeReport(
            reconciled: true,
            registrationStatus: status,
            terminatedExtensionCount: terminated,
            duplicateBundlePaths: duplicates
        )
    }

    /// Stops resident widget extension processes for this flavor right before
    /// Sparkle replaces the app bundle and relaunches.
    @discardableResult
    func prepareForInPlaceUpdate() -> Int {
        let terminated = terminateExtensions(extensionBundleIdentifier, appBundleURL)
        widgetUpgradeLogger.notice(
            "stopped \(terminated) resident widget extension process(es) before update relaunch"
        )
        return terminated
    }

    /// Registers the embedded widget `.appex` directly with `pluginkit -a`.
    /// On macOS 27.2, `LSRegisterURL(appBundleURL, true)` rebuilds the parent
    /// `.app` record without re-registering embedded `.appex` plugins, causing
    /// `kLSApplicationNotFoundErr (-10814)` and `Removed extensions [LS]`.
    static func registerWidgetExtension(at extensionURL: URL) -> OSStatus {
        guard FileManager.default.fileExists(atPath: extensionURL.path) else {
            return OSStatus(fnfErr)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = ["-a", extensionURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? noErr : OSStatus(process.terminationStatus)
        } catch {
            widgetUpgradeLogger.error(
                "failed to run pluginkit -a: \(error.localizedDescription, privacy: .public)"
            )
            return OSStatus(paramErr)
        }
    }

    /// Runs launch-time widget extension reconciliation off `@MainActor` so
    /// process termination (`usleep`) and `pluginkit -a` never stall startup.
    func reconcileAfterLaunchInBackground() {
        let previousVersion = defaults.string(forKey: Self.versionKey)
        let version = currentBundleVersion
        let appID = appBundleIdentifier
        let expectedURL = appBundleURL
        let extensionID = extensionBundleIdentifier
        let extensionURL = extensionBundleURL
        let findBundles = findRegisteredBundles
        let terminate = terminateExtensions
        let register = registerExtension
        let needsUpgrade = previousVersion != version
        let defaults = defaults
        let reload = reloadWidgets
        Task.detached(priority: .utility) {
            let duplicates = Self.duplicatePaths(
                expectedURL: expectedURL,
                appBundleIdentifier: appID,
                findRegisteredBundles: findBundles
            )
            if !duplicates.isEmpty {
                let joined = duplicates.joined(separator: ", ")
                widgetUpgradeLogger.warning(
                    "duplicate Curfew bundles registered in LaunchServices: \(joined, privacy: .public)"
                )
            }
            guard needsUpgrade else { return }
            let terminated = terminate(extensionID, expectedURL)
            let status = register(extensionURL)
            if status != noErr {
                widgetUpgradeLogger.error(
                    "pluginkit -a failed for \(extensionURL.path, privacy: .public): \(status)"
                )
            }
            await MainActor.run {
                reload()
                defaults.set(version, forKey: Self.versionKey)
                widgetUpgradeLogger.notice(
                    "reconciled widget extension for version \(version, privacy: .public) (stopped \(terminated))"
                )
            }
        }
    }

    private func duplicateBundlePaths() -> [String] {
        Self.duplicatePaths(
            expectedURL: appBundleURL,
            appBundleIdentifier: appBundleIdentifier,
            findRegisteredBundles: findRegisteredBundles
        )
    }

    private nonisolated static func duplicatePaths(
        expectedURL: URL,
        appBundleIdentifier: String,
        findRegisteredBundles: (String) -> [URL]
    ) -> [String] {
        let expectedPath = expectedURL.standardizedFileURL.path
        var seen = Set<String>()
        return findRegisteredBundles(appBundleIdentifier)
            .map(\.standardizedFileURL.path)
            .filter { $0 != expectedPath && seen.insert($0).inserted }
            .sorted()
    }

    /// Terminates running widget extension processes matching
    /// `extensionBundleIdentifier` so `chronod` spawns the newly installed
    /// binary instead of reusing a pre-upgrade process.
    static func terminateResidentWidgetExtensions(
        extensionBundleIdentifier: String,
        expectedAppURL: URL
    ) -> Int {
        WidgetExtensionProcessControl.terminateResident(
            extensionBundleIdentifier: extensionBundleIdentifier,
            expectedAppURL: expectedAppURL
        )
    }

    /// Matches a candidate process against `extensionBundleIdentifier`.
    static func matchesWidgetExtensionProcess(
        executablePath: String?,
        arguments: [String],
        extensionBundleIdentifier: String,
        expectedAppURL: URL,
        bundleIdentifierForAppexPath: (String) -> String? = {
            Bundle(url: URL(fileURLWithPath: $0))?.bundleIdentifier
        }
    ) -> Bool {
        WidgetExtensionProcessControl.matchesProcess(
            executablePath: executablePath,
            arguments: arguments,
            extensionBundleIdentifier: extensionBundleIdentifier,
            expectedAppURL: expectedAppURL,
            bundleIdentifierForAppexPath: bundleIdentifierForAppexPath
        )
    }

    /// Sends `SIGTERM`, polls briefly for exit, and escalates survivors to `SIGKILL`.
    static func terminatePIDs(
        _ pids: [pid_t],
        sendSignal: (pid_t, Int32) -> Int32 = { kill($0, $1) },
        isProcessAlive: (pid_t) -> Bool = WidgetExtensionProcessControl.defaultIsProcessAlive,
        sleepMicroseconds: (useconds_t) -> Void = { usleep($0) }
    ) -> Int {
        WidgetExtensionProcessControl.terminatePIDs(
            pids,
            sendSignal: sendSignal,
            isProcessAlive: isProcessAlive,
            sleepMicroseconds: sleepMicroseconds
        )
    }
}

// Process discovery and escalating termination live in `WidgetExtensionProcessControl`.
