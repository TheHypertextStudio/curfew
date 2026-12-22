import Foundation

/// Apps a work block never hides: Curfew, the apps macOS needs to stay usable,
/// the Protected Work terminals and the owner's password manager.
public nonisolated struct WorkBlockSafetySet: Equatable, Sendable {
    public static let systemSettingsBundleIDs: Set<String> = [
        "com.apple.systempreferences", "com.apple.systemsettings"
    ]

    private let ownBundleID: String?
    private let extra: Set<String>

    public init(
        ownBundleID: String?,
        terminalBundleIDs: [String] = [],
        passwordManagerBundleID: String? = nil
    ) {
        self.ownBundleID = ownBundleID
        var extra = Set(terminalBundleIDs.map { $0.lowercased() })
        extra.formUnion(Self.systemSettingsBundleIDs)
        if let passwordManagerBundleID { extra.insert(passwordManagerBundleID.lowercased()) }
        self.extra = extra
    }

    public func contains(_ bundleID: String) -> Bool {
        extra.contains(bundleID.lowercased())
            || CommitmentProtectedApplications.contains(bundleID, ownBundleIdentifier: ownBundleID)
    }
}

/// Whether one app may be frontmost under the current work block.
public nonisolated struct WorkBlockAppPolicy: Equatable, Sendable {
    public enum Decision: String, Equatable, Sendable {
        case allow = "allowed"
        case block = "blocked"
    }

    public let block: WorkBlockPolicy?
    public let safety: WorkBlockSafetySet
    /// Whether Chrome windows must come from a profile with the extension.
    /// False while nobody can add it, because every other browser is closed
    /// during a block and Chrome is the only one left.
    public let requiresChromeExtension: Bool

    public init(
        block: WorkBlockPolicy?,
        safety: WorkBlockSafetySet,
        requiresChromeExtension: Bool = true
    ) {
        self.block = block
        self.safety = safety
        self.requiresChromeExtension = requiresChromeExtension
    }

    /// Whether a block is running and not on a break.
    public var isEnforcing: Bool {
        guard let block else { return false }
        return block.state != .onBreak && block.state != .ended
    }

    public func decision(for bundleID: String) -> Decision {
        guard let block, block.state != .onBreak, block.state != .ended else { return .allow }
        if safety.contains(bundleID) { return .allow }
        if WorkBlockBrowsers.isWorkBrowser(bundleID) { return .allow }
        if WorkBlockBrowsers.isOtherBrowser(bundleID) { return .block }
        let candidate = bundleID.lowercased()
        let allowed = block.allowList.applicationBundleIDs.contains { $0.lowercased() == candidate }
        return allowed ? .allow : .block
    }

    /// A typed reason can let an ordinary app through, but never another
    /// browser, because sites must go through the extension.
    public func allowsReasonedAccess(for bundleID: String) -> Bool {
        !WorkBlockBrowsers.isOtherBrowser(bundleID)
    }

    /// Termination is the last resort for an app that keeps coming back, and
    /// it never applies to the safety set.
    public func mayTerminate(_ bundleID: String) -> Bool {
        decision(for: bundleID) == .block && !safety.contains(bundleID)
    }

    public static func auditDetail(bundleID: String, decision: Decision) -> [String: AuditValue] {
        ["bundleID": .string(bundleID), "decision": .string(decision.rawValue)]
    }
}

/// Counts failed hides so an app that refuses to hide twice within ten seconds
/// is terminated instead of staying usable.
public nonisolated struct WorkBlockHideTracker: Sendable {
    private var failures: [String: [Date]] = [:]

    public init() {}

    /// Records one failed hide and answers whether the app should now be terminated.
    public mutating func recordFailedHide(_ bundleID: String, at date: Date) -> Bool {
        let recent = (failures[bundleID] ?? []).filter { date.timeIntervalSince($0) <= 10 }
        failures[bundleID] = recent + [date]
        return recent.count + 1 >= 2
    }

    public mutating func reset(_ bundleID: String) {
        failures[bundleID] = nil
    }
}
