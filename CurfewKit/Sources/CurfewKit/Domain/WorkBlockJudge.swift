import Foundation

/// Decides whether one environment change belongs to the running work block.
///
/// The safety set, the block's required apps and sites, the owner's own
/// allowances and earlier model verdicts answer first. Everything else goes
/// to the model, and the judge blocks whatever the model cannot answer in
/// time, because a commitment device that opens on failure is no commitment.
public actor WorkBlockJudge {
    public static let defaultTimeout: Duration = .seconds(2)
    public static let failClosedReason =
        "Curfew couldn't check this against your task, so it stays closed."
    public static let listOnlyReason = "This isn't on the block's list."

    private let safety: WorkBlockSafetySet
    private let model: (any WorkBlockModelJudge)?
    private let timeout: Duration
    private var cache: [String: WorkBlockVerdict] = [:]
    private var cacheBlockKey: String?

    /// Whether a model can answer, so the blocked panel and Settings can say
    /// that this Mac checks against the list only.
    public nonisolated var checksWithModel: Bool { hasModel }
    private nonisolated let hasModel: Bool

    public init(
        safety: WorkBlockSafetySet,
        model: (any WorkBlockModelJudge)?,
        timeout: Duration = WorkBlockJudge.defaultTimeout
    ) {
        self.safety = safety
        self.model = model
        self.hasModel = model != nil
        self.timeout = timeout
    }

    public func verdict(
        for change: EnvironmentChange,
        input: WorkBlockJudgeInput
    ) async -> WorkBlockVerdict {
        if let fast = Self.fastPath(change, input: input, safety: safety) { return fast }
        if cacheBlockKey != input.blockKey {
            cache = [:]
            cacheBlockKey = input.blockKey
        }
        if let cached = Self.cacheKeys(for: change).lazy.compactMap({ self.cache[$0] }).first {
            return WorkBlockVerdict(
                decision: cached.decision,
                reason: cached.reason,
                cacheScope: cached.cacheScope,
                decidedBy: .cache
            )
        }
        // Without a model the block works from its list alone, as it did
        // before the judge existed, and says so instead of claiming a failure.
        guard let model else {
            return WorkBlockVerdict(
                decision: .block,
                reason: Self.listOnlyReason,
                cacheScope: .exact,
                decidedBy: .failClosed
            )
        }
        let answer: WorkBlockModelAnswer
        do {
            answer = try await Self.ask(model, change: change, input: input, timeout: timeout)
        } catch {
            return Self.failClosed
        }
        let scope = Self.effectiveScope(answer.cacheScope, for: change)
        let verdict = WorkBlockVerdict(
            decision: answer.decision,
            reason: answer.reason,
            cacheScope: scope,
            decidedBy: .model
        )
        if let key = Self.cacheKey(for: change, scope: scope), input.blockKey == cacheBlockKey {
            cache[key] = verdict
        }
        return verdict
    }

    /// Answers without the model, or returns `nil` when only the model can decide.
    public static func fastPath(
        _ change: EnvironmentChange,
        input: WorkBlockJudgeInput,
        safety: WorkBlockSafetySet
    ) -> WorkBlockVerdict? {
        let bundleID = change.bundleID.lowercased()
        if change.kind == .tab {
            return tabFastPath(change, input: input)
        }
        if safety.contains(change.bundleID) {
            return allow("This stays open in every work block.", .app, .safetySet)
        }
        if WorkBlockBrowsers.isOtherBrowser(bundleID) {
            return WorkBlockVerdict(
                decision: .block,
                reason: "Websites open in Chrome during a work block.",
                cacheScope: .app,
                decidedBy: .safetySet
            )
        }
        if change.kind == .chromeProfile, let profileKey = change.profileKey,
           input.allowList.chromeProfileIDs.contains(profileKey) {
            return allow("This Chrome profile is part of the block.", .app, .required)
        }
        if change.kind != .chromeProfile, WorkBlockBrowsers.isWorkBrowser(bundleID) {
            return allow("Chrome checks each tab on its own.", .app, .safetySet)
        }
        if input.requiredApps.contains(bundleID) {
            return allow("This app is part of the block.", .app, .required)
        }
        if input.ownerAllowedApps.contains(where: { $0.lowercased() == bundleID }) {
            return allow("You allowed this until the block ends.", .app, .owner)
        }
        return nil
    }

    private static func tabFastPath(
        _ change: EnvironmentChange,
        input: WorkBlockJudgeInput
    ) -> WorkBlockVerdict? {
        guard let url = change.url else {
            return allow("An empty tab has nothing to check.", .exact, .safetySet)
        }
        if browserOwnPages.contains(where: { url.lowercased().hasPrefix($0) }) {
            return allow("An empty tab has nothing to check.", .exact, .safetySet)
        }
        guard let destination = change.destination else {
            return WorkBlockVerdict(
                decision: .block,
                reason: "Only websites open during a work block.",
                cacheScope: .exact,
                decidedBy: .safetySet
            )
        }
        if input.requiredSites.contains(where: { $0.allows(destination) }) {
            return allow("This site is part of the block.", .host, .required)
        }
        return nil
    }

    private static let browserOwnPages = ["chrome://newtab", "about:blank", "chrome-search://"]

    private static func allow(
        _ reason: String,
        _ scope: WorkBlockVerdict.CacheScope,
        _ decidedBy: WorkBlockVerdict.DecidedBy
    ) -> WorkBlockVerdict {
        WorkBlockVerdict(decision: .allow, reason: reason, cacheScope: scope, decidedBy: decidedBy)
    }

    private static let failClosed = WorkBlockVerdict(
        decision: .block,
        reason: failClosedReason,
        cacheScope: .exact,
        decidedBy: .failClosed
    )

    /// A tab verdict never covers all of Chrome, and an app verdict has no host.
    static func effectiveScope(
        _ scope: WorkBlockVerdict.CacheScope,
        for change: EnvironmentChange
    ) -> WorkBlockVerdict.CacheScope {
        switch (change.kind, scope) {
        case (.tab, .app): .host
        case (.tab, _): scope
        case (_, .host): .app
        default: scope
        }
    }

    static func cacheKey(
        for change: EnvironmentChange,
        scope: WorkBlockVerdict.CacheScope
    ) -> String? {
        let bundleID = change.bundleID.lowercased()
        switch (change.kind, scope) {
        case (.tab, .exact):
            return change.destination.map { "url:\($0.origin)\($0.path)" }
        case (.tab, _):
            return change.host.map { "host:\($0)" }
        case (.chromeProfile, _):
            return change.profileKey.map { "profile:\($0)" }
        case (.window, .exact):
            return "window:\(bundleID):\(change.windowTitle ?? "")"
        default:
            return "app:\(bundleID)"
        }
    }

    /// The narrowest key first, so an exact verdict wins over a broader one.
    static func cacheKeys(for change: EnvironmentChange) -> [String] {
        let scopes: [WorkBlockVerdict.CacheScope] = [.exact, .host, .app]
        var keys: [String] = []
        for scope in scopes {
            if let key = cacheKey(for: change, scope: scope), !keys.contains(key) {
                keys.append(key)
            }
        }
        return keys
    }

    private static func ask(
        _ model: any WorkBlockModelJudge,
        change: EnvironmentChange,
        input: WorkBlockJudgeInput,
        timeout: Duration
    ) async throws -> WorkBlockModelAnswer {
        try await withThrowingTaskGroup(of: WorkBlockModelAnswer.self) { group in
            group.addTask { try await model.judge(change, input: input) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw WorkBlockModelJudgeError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw WorkBlockModelJudgeError.timedOut
            }
            return first
        }
    }
}
