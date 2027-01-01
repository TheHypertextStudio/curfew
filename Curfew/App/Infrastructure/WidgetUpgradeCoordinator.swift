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
/// into `bundleStubNotSupported` version mismatches.
@MainActor
final class WidgetUpgradeCoordinator {
    static let versionKey = "curfew.widget.lastReconciledBundleVersion.v1"

    private let defaults: UserDefaults
    private let currentBundleVersion: String
    private let appBundleURL: URL
    private let appBundleIdentifier: String
    private let extensionBundleIdentifier: String
    private let registerBundleURL: (URL) -> OSStatus
    private let terminateExtensions: (String, URL) -> Int
    private let reloadWidgets: () -> Void
    private let findRegisteredBundles: (String) -> [URL]

    init(
        defaults: UserDefaults,
        currentBundleVersion: String,
        appBundleURL: URL,
        appBundleIdentifier: String,
        extensionBundleIdentifier: String,
        registerBundleURL: @escaping (URL) -> OSStatus,
        terminateExtensions: @escaping (String, URL) -> Int,
        reloadWidgets: @escaping () -> Void,
        findRegisteredBundles: @escaping (String) -> [URL]
    ) {
        self.defaults = defaults
        self.currentBundleVersion = currentBundleVersion
        self.appBundleURL = appBundleURL
        self.appBundleIdentifier = appBundleIdentifier
        self.extensionBundleIdentifier = extensionBundleIdentifier
        self.registerBundleURL = registerBundleURL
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
            registerBundleURL: { url in
                LSRegisterURL(url as CFURL, true)
            },
            terminateExtensions: { bundleID, expectedAppURL in
                terminateResidentWidgetExtensions(
                    extensionBundleIdentifier: bundleID,
                    expectedAppURL: expectedAppURL
                )
            },
            reloadWidgets: {
                WidgetCenter.shared.reloadTimelines(ofKind: CurfewWidgetIdentity.kind)
                ControlCenter.shared.reloadControls(ofKind: CurfewWidgetIdentity.controlKind)
            },
            findRegisteredBundles: { bundleID in
                NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
                    .map(\.standardizedFileURL)
            }
        )
    }

    /// Re-registers the parent `.app` bundle (never the `.appex` directly,
    /// which LaunchServices rejects with `-10811`), stops stale widget
    /// extension processes, and requests fresh widget and control reloads
    /// whenever the running bundle version changed since last launch.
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

        let status = registerBundleURL(appBundleURL)
        if status != noErr {
            widgetUpgradeLogger.error(
                "LSRegisterURL failed for \(self.appBundleURL.path, privacy: .public): \(status)"
            )
        }
        let terminated = terminateExtensions(extensionBundleIdentifier, appBundleURL)
        reloadWidgets()
        defaults.set(currentBundleVersion, forKey: Self.versionKey)
        let version = currentBundleVersion
        widgetUpgradeLogger.info(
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
        widgetUpgradeLogger.info(
            "stopped \(terminated) resident widget extension process(es) before update relaunch"
        )
        return terminated
    }

    private func duplicateBundlePaths() -> [String] {
        let expectedPath = appBundleURL.standardizedFileURL.path
        var seen = Set<String>()
        return findRegisteredBundles(appBundleIdentifier)
            .map(\.standardizedFileURL.path)
            .filter { $0 != expectedPath && seen.insert($0).inserted }
            .sorted()
    }

    /// Terminates running widget extension processes whose bundle identifier
    /// matches `extensionBundleIdentifier` so `chronod` spawns the newly
    /// installed binary instead of reusing a pre-upgrade process.
    static func terminateResidentWidgetExtensions(
        extensionBundleIdentifier: String,
        expectedAppURL: URL
    ) -> Int {
        let expectedBundlePath = expectedAppURL.standardizedFileURL.path
        let executableSuffix = "/Contents/PlugIns/CurfewWidget.appex/Contents/MacOS/CurfewWidget"
        let bufferCount = proc_listallpids(nil, 0)
        guard bufferCount > 0 else { return 0 }
        var pids = [pid_t](repeating: 0, count: Int(bufferCount) + 64)
        let pidCount = pids.withUnsafeMutableBytes { raw in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard pidCount > 0 else { return 0 }
        let count = Int(pidCount)
        let selfPID = getpid()
        var terminated = 0
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for index in 0 ..< min(count, pids.count) {
            let pid = pids[index]
            guard pid > 0, pid != selfPID else { continue }
            let length = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            guard length > 0 else { continue }
            let path = pathBuffer.withUnsafeBufferPointer { buffer -> String? in
                let bytes = buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
                return String(bytes: bytes, encoding: .utf8)
            }
            guard let path, path.hasSuffix(executableSuffix) else { continue }
            let appexPath = String(path.dropLast("/Contents/MacOS/CurfewWidget".count))
            let bundleID = Bundle(url: URL(fileURLWithPath: appexPath))?.bundleIdentifier
            let matchesExpected = appexPath.hasPrefix(expectedBundlePath + "/")
            guard bundleID == extensionBundleIdentifier || matchesExpected else { continue }
            if kill(pid, SIGTERM) == 0 {
                terminated += 1
            }
        }
        return terminated
    }
}
