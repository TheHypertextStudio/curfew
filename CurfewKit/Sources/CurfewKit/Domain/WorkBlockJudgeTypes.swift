import Foundation

/// What the owner is meant to be doing during a work block. A trigger fills it
/// from the calendar event, the Docket task or the owner's own words, and the
/// judge hands all of it to the on-device model.
public nonisolated struct WorkBlockContext: Codable, Equatable, Hashable, Sendable {
    public var title: String
    public var details: String
    public var requiredApps: Set<String>
    public var requiredSites: Set<BrowserDestinationScope>

    public init(
        title: String,
        details: String = "",
        requiredApps: Set<String> = [],
        requiredSites: Set<BrowserDestinationScope> = []
    ) {
        self.title = title
        self.details = details
        self.requiredApps = requiredApps
        self.requiredSites = requiredSites
    }
}

/// One change to what is in front of the owner: an app, a window, a Chrome
/// tab or a Chrome profile.
public nonisolated struct EnvironmentChange: Codable, Equatable, Hashable, Sendable {
    public nonisolated enum Kind: String, Codable, Sendable {
        case appLaunch = "app_launch"
        case appActivate = "app_activate"
        case window
        case tab
        case chromeProfile = "chrome_profile"
    }

    public let kind: Kind
    public let bundleID: String
    public let appName: String
    public let windowTitle: String?
    public let url: String?
    public let tabTitle: String?
    public let profileKey: String?

    public init(
        kind: Kind,
        bundleID: String,
        appName: String,
        windowTitle: String? = nil,
        url: String? = nil,
        tabTitle: String? = nil,
        profileKey: String? = nil
    ) {
        self.kind = kind
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.url = url
        self.tabTitle = tabTitle
        self.profileKey = profileKey
    }

    var destination: NormalizedHTTPDestination? {
        url.flatMap { try? NormalizedHTTPDestination($0) }
    }

    var host: String? {
        destination.flatMap { URLComponents(string: $0.origin)?.host }
    }
}

/// The judge's answer for one environment change.
public nonisolated struct WorkBlockVerdict: Codable, Equatable, Sendable {
    public nonisolated enum Decision: String, Codable, Sendable {
        case allow
        case block
    }

    /// How far a model verdict carries to later changes in the same block.
    public nonisolated enum CacheScope: String, Codable, Sendable {
        case exact
        case host
        case app
    }

    public nonisolated enum DecidedBy: String, Codable, Sendable {
        case safetySet = "safety_set"
        case required
        case owner
        case cache
        case model
        /// A provider plugin answered, as `schemas/work-block-provider.json` allows.
        case plugin
        case failClosed = "fail_closed"
    }

    public let decision: Decision
    public let reason: String
    public let cacheScope: CacheScope
    public let decidedBy: DecidedBy

    public init(decision: Decision, reason: String, cacheScope: CacheScope, decidedBy: DecidedBy) {
        self.decision = decision
        self.reason = reason
        self.cacheScope = cacheScope
        self.decidedBy = decidedBy
    }
}

/// Everything about the running blocks that the judge reads.
public nonisolated struct WorkBlockJudgeInput: Equatable, Sendable {
    /// Identifies the set of running blocks, so a cached verdict never outlives them.
    public let blockKey: String
    public let contexts: [WorkBlockContext]
    public let allowList: WorkBlockAllowList
    /// Apps the owner let through with "Allow until block ends".
    public let ownerAllowedApps: Set<String>

    public init(
        blockKey: String,
        contexts: [WorkBlockContext],
        allowList: WorkBlockAllowList,
        ownerAllowedApps: Set<String> = []
    ) {
        self.blockKey = blockKey
        self.contexts = contexts
        self.allowList = allowList
        self.ownerAllowedApps = ownerAllowedApps
    }

    public init(policy: WorkBlockPolicy) {
        self.init(
            blockKey: policy.blocks.map(\.id.uuidString).sorted().joined(separator: "+"),
            contexts: policy.blocks.map(\.context),
            allowList: policy.allowList,
            ownerAllowedApps: policy.blocks.reduce(into: Set<String>()) {
                $0.formUnion($1.addedApplicationBundleIDs)
            }
        )
    }

    var requiredApps: Set<String> {
        Set(allowList.applicationBundleIDs.map { $0.lowercased() })
            .union(contexts.flatMap(\.requiredApps).map { $0.lowercased() })
    }

    var requiredSites: Set<BrowserDestinationScope> {
        allowList.webScopes.union(contexts.flatMap(\.requiredSites))
    }
}

/// What the on-device model says about one change.
public nonisolated struct WorkBlockModelAnswer: Equatable, Sendable {
    public let decision: WorkBlockVerdict.Decision
    public let reason: String
    public let cacheScope: WorkBlockVerdict.CacheScope

    public init(
        decision: WorkBlockVerdict.Decision,
        reason: String,
        cacheScope: WorkBlockVerdict.CacheScope
    ) {
        self.decision = decision
        self.reason = reason
        self.cacheScope = cacheScope
    }
}

public nonisolated enum WorkBlockModelJudgeError: Error, Equatable, Sendable {
    case unavailable
    case timedOut
}

/// The on-device model that decides anything the fast path cannot. The Mac
/// uses Apple Foundation Models and Android uses Gemini Nano.
public protocol WorkBlockModelJudge: Sendable {
    func judge(_ change: EnvironmentChange, input: WorkBlockJudgeInput) async throws
        -> WorkBlockModelAnswer
}

public extension WorkBlockContext {
    /// The context a calendar event gives: its title, its notes, and every web
    /// link in the notes or the event's URL field as a required site.
    static func calendarEvent(title: String, notes: String?, url: URL?) -> Self {
        let notes = notes ?? ""
        var links = webLinks(in: notes)
        if let url { links.append(url) }
        return Self(
            title: title,
            details: notes,
            requiredSites: Set(links.compactMap(siteScope(for:)))
        )
    }

    /// The context a Docket task gives. Docket sends a description when it has one.
    static func docketTask(title: String, description: String?) -> Self {
        Self(title: title, details: description ?? "")
    }

    /// A link to a page opens its whole site, because a meeting or a document
    /// link rarely covers everything the work on that site needs.
    private static func siteScope(for url: URL) -> BrowserDestinationScope? {
        guard let destination = try? NormalizedHTTPDestination(url.absoluteString) else {
            return nil
        }
        return try? BrowserDestinationScope.validatedOrigin(destination.origin)
    }

    private static func webLinks(in text: String) -> [URL] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.link
                      .rawValue
              ) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap { match in
            guard let url = match.url else { return nil }
            // The detector fills in http for a bare domain such as
            // github.com/team. Sites are reached over https, so a link typed
            // without a scheme means the https site.
            guard url.scheme == "http",
                  let typed = Range(match.range, in: text),
                  !text[typed].contains("://") else { return url }
            return URL(string: "https://\(text[typed])") ?? url
        }
    }
}
