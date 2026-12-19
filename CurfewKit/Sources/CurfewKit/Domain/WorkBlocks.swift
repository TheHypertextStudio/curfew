import Foundation

/// What started a work block. Every trigger feeds the same ``WorkBlockEngine``.
public nonisolated enum WorkBlockSource: String, Codable, CaseIterable, Sendable {
    case docket
    case calendar
    case schedule
    case manual
    case hook

    public var displayName: String {
        switch self {
        case .docket: "Docket task"
        case .calendar: "Calendar event"
        case .schedule: "Work schedule"
        case .manual: "Started by you"
        case .hook: "Script or webhook"
        }
    }
}

/// The apps, websites and Chrome profiles a work block lets through.
public nonisolated struct WorkBlockAllowList: Codable, Equatable, Hashable, Sendable {
    public var applicationBundleIDs: Set<String>
    public var webScopes: Set<BrowserDestinationScope>
    public var chromeProfileIDs: Set<String>

    public init(
        applicationBundleIDs: Set<String> = [],
        webScopes: Set<BrowserDestinationScope> = [],
        chromeProfileIDs: Set<String> = []
    ) {
        self.applicationBundleIDs = applicationBundleIDs
        self.webScopes = webScopes
        self.chromeProfileIDs = chromeProfileIDs
    }

    public func merged(with other: Self) -> Self {
        Self(
            applicationBundleIDs: applicationBundleIDs.union(other.applicationBundleIDs),
            webScopes: webScopes.union(other.webScopes),
            chromeProfileIDs: chromeProfileIDs.union(other.chromeProfileIDs)
        )
    }
}

/// A saved allow list the owner names after the work it is for, such as "Snorkel".
public nonisolated struct WorkBlockProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var allowList: WorkBlockAllowList
    public var isDefault: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        allowList: WorkBlockAllowList = .init(),
        isDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.allowList = allowList
        self.isDefault = isDefault
    }

    /// The profile a calendar event or task title selects: an exact name match,
    /// then the longest profile name the title contains, then the default.
    public static func matching(title: String, in profiles: [Self]) -> Self? {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = profiles.first(where: {
            $0.name.compare(normalizedTitle, options: [.caseInsensitive, .diacriticInsensitive])
                == .orderedSame
        }) {
            return exact
        }
        let contained = profiles
            .filter { !$0.name.isEmpty }
            .filter {
                normalizedTitle.range(
                    of: $0.name,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
            }
            .max { $0.name.count < $1.name.count }
        return contained ?? profiles.first(where: \.isDefault)
    }
}

/// One report from a trigger that a block exists.
public nonisolated struct WorkBlockObservation: Equatable, Sendable {
    public let source: WorkBlockSource
    /// Stable identity within the source, such as a calendar event id or a Docket session id.
    public let key: String
    public let title: String
    public let start: Date
    /// `nil` means the block runs until its source ends it, as a Docket task does.
    public let plannedEnd: Date?
    public let allowList: WorkBlockAllowList
    /// What the work is, for the judge. A trigger without details sends the title alone.
    public let context: WorkBlockContext
    public let observedAt: Date

    public init(
        source: WorkBlockSource,
        key: String,
        title: String,
        start: Date,
        plannedEnd: Date?,
        allowList: WorkBlockAllowList,
        context: WorkBlockContext? = nil,
        observedAt: Date
    ) {
        self.source = source
        self.key = key
        self.title = title
        self.start = start
        self.plannedEnd = plannedEnd
        self.allowList = allowList
        self.context = context ?? WorkBlockContext(title: title)
        self.observedAt = observedAt
    }
}

public nonisolated enum WorkBlockState: String, Codable, Sendable {
    case active
    case onBreak = "break"
    case ended
    case unhealthy
}

public nonisolated struct WorkBlock: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let source: WorkBlockSource
    public let key: String
    public var title: String
    public let start: Date
    public var plannedEnd: Date?
    public var allowList: WorkBlockAllowList
    /// Apps the owner added with a typed reason during this block. A source's
    /// next report never removes them, and they leave with the block.
    public var addedApplicationBundleIDs: Set<String> = []
    /// Websites the owner allowed with a typed reason from Chrome's blocked
    /// page. Like added apps, they leave with the block.
    public var addedWebScopes: Set<BrowserDestinationScope> = []
    /// Each block allows one break, so a break cannot be renewed into a way out.
    public var hasTakenBreak = false
    public var hasEnded: Bool
    /// Optional so blocks saved before the judge existed still load.
    var storedContext: WorkBlockContext?

    public var context: WorkBlockContext {
        storedContext ?? WorkBlockContext(title: title)
    }

    enum CodingKeys: String, CodingKey {
        case id, source, key, title, start, plannedEnd, allowList
        case addedApplicationBundleIDs, addedWebScopes, hasTakenBreak, hasEnded
    }

    var effectiveAllowList: WorkBlockAllowList {
        var list = allowList
        list.applicationBundleIDs.formUnion(addedApplicationBundleIDs)
        list.webScopes.formUnion(addedWebScopes)
        return list
    }

    func isRunning(at date: Date) -> Bool {
        guard !hasEnded, start <= date else { return false }
        guard let plannedEnd else { return true }
        return date < plannedEnd
    }
}

/// The one policy every enforcer reads while any block runs.
public nonisolated struct WorkBlockPolicy: Equatable, Sendable {
    public let blocks: [WorkBlock]
    public let allowList: WorkBlockAllowList
    /// `nil` while any running block is open-ended.
    public let plannedEnd: Date?
    public let state: WorkBlockState
}

/// Resolves every trigger's observations into one current work-block policy.
///
/// The engine is a commitment device, so a block only grows: a newer
/// observation may extend it or widen nothing, and a source may end a block
/// early only when the block never promised an end.
public nonisolated struct WorkBlockEngine: Codable, Equatable, Sendable {
    public private(set) var blocks: [WorkBlock] = []
    private var lastObservation: [WorkBlockSource: Date] = [:]
    private var unhealthySources: Set<WorkBlockSource> = []
    private var breakEndsAt: Date?
    /// When the owner last ran break-glass. A source's report about anything
    /// that started before then cannot bring an ended block back.
    private var breakGlassAt: Date?

    public init() {}

    @discardableResult
    public mutating func submit(_ observation: WorkBlockObservation) -> Bool {
        guard accept(observation.source, at: observation.observedAt) else { return false }
        if let breakGlassAt, observation.start < breakGlassAt { return false }
        prune(at: observation.observedAt)
        if let index = blocks.firstIndex(where: {
            $0.source == observation.source && $0.key == observation.key && !$0.hasEnded
        }) {
            blocks[index].title = observation.title
            blocks[index].allowList = observation.allowList
            blocks[index].storedContext = observation.context
            blocks[index].plannedEnd = Self.later(blocks[index].plannedEnd, observation.plannedEnd)
            return true
        }
        if let plannedEnd = observation.plannedEnd, plannedEnd <= observation.observedAt {
            return false
        }
        blocks.append(WorkBlock(
            id: UUID(),
            source: observation.source,
            key: observation.key,
            title: observation.title,
            start: observation.start,
            plannedEnd: observation.plannedEnd,
            allowList: observation.allowList,
            hasEnded: false,
            storedContext: observation.context
        ))
        return true
    }

    /// Ends an open-ended block. A block with a planned end ignores this and
    /// runs until that end.
    @discardableResult
    public mutating func end(source: WorkBlockSource, key: String, observedAt: Date) -> Bool {
        guard accept(source, at: observedAt), let index = blocks.firstIndex(where: {
            $0.source == source && $0.key == key && !$0.hasEnded
        }), blocks[index].plannedEnd == nil else { return false }
        blocks[index].hasEnded = true
        prune(at: observedAt)
        return true
    }

    /// Ends every open-ended block from one source, as when Docket reports no running task.
    public mutating func endAll(from source: WorkBlockSource, observedAt: Date) {
        for block in blocks where block.source == source && !block.hasEnded {
            end(source: source, key: block.key, observedAt: observedAt)
        }
    }

    /// Break-glass is the one way to end a block early: it ends every block
    /// that started before the release, whatever its source or planned end.
    public mutating func honorBreakGlass(issuedAt date: Date) {
        guard breakGlassAt.map({ date > $0 }) ?? true else { return }
        breakGlassAt = date
        for index in blocks.indices where blocks[index].start <= date {
            blocks[index].hasEnded = true
        }
        breakEndsAt = nil
        prune(at: date)
    }

    /// "Allow until block ends": the app stays allowed for the rest of every block
    /// running now, and for no block after them.
    public mutating func allowApplicationForRunningBlocks(_ bundleID: String, at date: Date) {
        for index in blocks.indices where blocks[index].isRunning(at: date) {
            blocks[index].addedApplicationBundleIDs.insert(bundleID)
        }
    }

    /// "Allow until block ends" for a website, by the same rule as for apps.
    public mutating func allowWebsiteForRunningBlocks(
        _ scope: BrowserDestinationScope,
        at date: Date
    ) {
        for index in blocks.indices where blocks[index].isRunning(at: date) {
            blocks[index].addedWebScopes.insert(scope)
        }
    }

    public mutating func markUnhealthy(_ source: WorkBlockSource) {
        unhealthySources.insert(source)
    }

    public mutating func markHealthy(_ source: WorkBlockSource) {
        unhealthySources.remove(source)
    }

    public func canTakeBreak(at date: Date) -> Bool {
        let running = blocks.filter { $0.isRunning(at: date) }
        guard !running.isEmpty, !isOnBreak(at: date) else { return false }
        return running.allSatisfy { !$0.hasTakenBreak }
    }

    /// Starts the one break every running block allows. It returns `false`
    /// when a running block has already had its break.
    @discardableResult
    public mutating func takeBreak(for duration: TimeInterval, at date: Date) -> Bool {
        guard canTakeBreak(at: date) else { return false }
        for index in blocks.indices where blocks[index].isRunning(at: date) {
            blocks[index].hasTakenBreak = true
        }
        breakEndsAt = date.addingTimeInterval(duration)
        return true
    }

    /// When the running break ends, or `nil` when no break is running.
    public func breakEnd(at date: Date) -> Date? {
        isOnBreak(at: date) ? breakEndsAt : nil
    }

    private func isOnBreak(at date: Date) -> Bool {
        breakEndsAt.map { date < $0 } ?? false
    }

    public mutating func beginBreak(until date: Date) {
        breakEndsAt = date
    }

    public func policy(at date: Date) -> WorkBlockPolicy? {
        let running = blocks.filter { $0.isRunning(at: date) }
        guard !running.isEmpty else { return nil }
        let allowList = running.dropFirst().reduce(running[0].effectiveAllowList) {
            $0.merged(with: $1.effectiveAllowList)
        }
        let plannedEnd: Date? = running.contains { $0.plannedEnd == nil }
            ? nil
            : running.compactMap(\.plannedEnd).max()
        let state: WorkBlockState = if running.contains(where: {
            unhealthySources.contains($0.source)
        }) {
            .unhealthy
        } else if let breakEndsAt, date < breakEndsAt {
            .onBreak
        } else {
            .active
        }
        return WorkBlockPolicy(
            blocks: running,
            allowList: allowList,
            plannedEnd: plannedEnd,
            state: state
        )
    }

    private mutating func accept(_ source: WorkBlockSource, at date: Date) -> Bool {
        if let last = lastObservation[source], date < last { return false }
        lastObservation[source] = date
        return true
    }

    private mutating func prune(at date: Date) {
        blocks.removeAll { block in
            block.hasEnded || (block.plannedEnd.map { $0 <= date } ?? false)
        }
    }

    private static func later(_ lhs: Date?, _ rhs: Date?) -> Date? {
        guard let lhs, let rhs else { return nil }
        return max(lhs, rhs)
    }
}

/// Blocks saved before websites could be allowed from Chrome's blocked page
/// have no `addedWebScopes`; they decode with none.
public extension WorkBlock {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.source = try container.decode(WorkBlockSource.self, forKey: .source)
        self.key = try container.decode(String.self, forKey: .key)
        self.title = try container.decode(String.self, forKey: .title)
        self.start = try container.decode(Date.self, forKey: .start)
        self.plannedEnd = try container.decodeIfPresent(Date.self, forKey: .plannedEnd)
        self.allowList = try container.decode(WorkBlockAllowList.self, forKey: .allowList)
        self.addedApplicationBundleIDs = try container.decode(
            Set<String>.self,
            forKey: .addedApplicationBundleIDs
        )
        self.addedWebScopes = try container.decodeIfPresent(
            Set<BrowserDestinationScope>.self,
            forKey: .addedWebScopes
        ) ?? []
        self.hasTakenBreak = try container.decode(Bool.self, forKey: .hasTakenBreak)
        self.hasEnded = try container.decode(Bool.self, forKey: .hasEnded)
    }
}
