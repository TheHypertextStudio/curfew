import CurfewKit
import Foundation
import OSLog

private let browserLogger = Logger(subsystem: "studio.hypertext.curfew", category: "browser")

@MainActor
final class BrowserNativeRuntime {
    let coordinator: DocketBrowserPolicyCoordinator
    let workBlocks: WorkBlockCoordinator
    private let store: BrowserNativeStore
    private var source: DispatchSourceFileSystemObject?
    private var maintenance: Task<Void, Never>?
    private var processing = false
    private var stopped = false
    private var acceptsPolicyCallbacks = false
    /// The work block state Chrome last received, so the tick republishes
    /// only when a block starts, breaks or ends.
    private var publishedWorkBlock: WorkBlockPolicy?
    private let startupIsAllowed: () -> Bool
    private let installForStartup: (() throws -> Void)?
    private let flavor: CurfewFlavor
    /// Opens Settings on Work blocks when Chrome's blocked page asks.
    var onOpenSettings: (() -> Void)?
    /// The on-device judge for tabs. `nil` keeps Chrome on the block's list alone.
    var judgeTab: (@MainActor (EnvironmentChange, WorkBlockPolicy) async -> WorkBlockVerdict)?
    private(set) var installationError: String?
    private(set) var enforcementEnabled = false

    init(
        store: BrowserNativeStore = BrowserNativeStore(),
        coordinator: DocketBrowserPolicyCoordinator? = nil,
        workBlocks: WorkBlockCoordinator? = nil,
        flavor: CurfewFlavor = .current,
        startupIsAllowed: (() -> Bool)? = nil,
        installForStartup: (() throws -> Void)? = nil
    ) {
        self.store = store
        self.flavor = flavor
        self.coordinator = coordinator ?? DocketBrowserPolicyCoordinator()
        self.workBlocks = workBlocks ?? WorkBlockCoordinator(store: Self.defaultWorkBlockStore())
        self.startupIsAllowed = startupIsAllowed ?? {
            Self.allowsStartup(
                isUnitTestHost: RuntimeEnvironment.isUnitTestHost,
                isDemoFixture: RuntimeEnvironment.isDemoFixture
            )
        }
        self.installForStartup = installForStartup
        if let record = try? store.readPolicy(),
           let policy = record.policy,
           let identity = record.retainedSessionIdentity,
           identity.sessionID == policy.sessionID {
            self.coordinator.restoreRetainedSessionIdentity(identity)
        }
        self.coordinator.onPolicyChanged = { [weak self] policy in
            guard let self else { return }
            // Work blocks follow Docket even while Chrome enforcement is off,
            // because app blocking does not depend on the browser.
            self.workBlocks.observeDocket(policy, at: Date())
            guard !stopped, acceptsPolicyCallbacks else { return }
            do {
                try publishPolicy(docket: policy, enabled: enforcementEnabled)
            } catch {
                browserLogger.error("Browser policy snapshot could not be saved.")
            }
        }
    }

    deinit {
        source?.cancel()
        maintenance?.cancel()
    }

    /// Unit tests must never write work blocks into the owner's Application Support.
    private static func defaultWorkBlockStore() -> WorkBlockStore {
        guard RuntimeEnvironment.isUnitTestHost || RuntimeEnvironment.isDemoFixture else {
            return WorkBlockStore()
        }
        return WorkBlockStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "curfew-work-blocks-\(UUID().uuidString)",
                    isDirectory: true
                )
        )
    }

    static func allowsStartup(isUnitTestHost: Bool, isDemoFixture: Bool) -> Bool {
        !isUnitTestHost && !isDemoFixture
    }

    func start() {
        guard flavor != .development, maintenance == nil, startupIsAllowed() else { return }
        do {
            if let installForStartup {
                try installForStartup()
            } else {
                try install()
            }
            try publishPolicy(
                docket: coordinator.policy(at: Date()),
                enabled: enforcementEnabled
            )
            acceptsPolicyCallbacks = true
            stopped = false
            watchDirectory()
            coordinator.startPolling()
            maintenance = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    await processPending()
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        } catch {
            stopped = true
            installationError = "Chrome browser integration could not be installed."
            browserLogger.error("Browser integration installation failed.")
        }
    }

    func stop() {
        stopped = true
        source?.cancel()
        source = nil
        maintenance?.cancel()
        maintenance = nil
        acceptsPolicyCallbacks = false
        coordinator.stopPolling()
    }

    func install() throws {
        guard flavor != .development else { throw BrowserNativeError.invalidIdentity }
        let extensionID = flavor == .development
            ? BrowserNativeInstallation.developmentExtensionID
            : Bundle.main.object(forInfoDictionaryKey: "CurfewBrowserExtensionID") as? String ?? ""
        try BrowserNativeInstallation.install(
            extensionID: extensionID,
            executable: Bundle.main.bundleURL
                .appendingPathComponent("Contents/Resources/studio.hypertext.curfew.browser"),
            flavor: flavor
        )
        installationError = nil
    }

    func health(at date: Date) -> BrowserNativeHealth? {
        try? store.health(at: date)
    }

    func isInstalled() -> Bool {
        (try? store.isActive()) == true
    }

    func configureEnforcementForStartup(_ enabled: Bool) {
        enforcementEnabled = enabled
    }

    func setEnforcementEnabled(_ enabled: Bool, at date: Date = Date()) throws {
        try publishPolicy(docket: coordinator.policy(at: date), enabled: enabled, at: date)
        enforcementEnabled = enabled
        acceptsPolicyCallbacks = true
    }

    func processPending() async {
        guard !processing, !stopped else { return }
        processing = true
        defer { processing = false }
        do {
            try store.prune(at: Date())
            for entry in try store.pending(at: Date()) {
                if entry.request.type == .judgeDestination {
                    let response = await judgeForWorkBlock(entry.request, at: Date())
                    guard !stopped else { return }
                    try publishPolicy(
                        docket: coordinator.policy(at: Date()),
                        enabled: enforcementEnabled
                    )
                    try store.resolve(id: entry.id, result: response, at: Date())
                    browserLogger.info("work block judged \(response.decision, privacy: .public)")
                    continue
                }
                if let response = answerForWorkBlock(entry.request, at: Date()) {
                    guard !stopped else { return }
                    try publishPolicy(
                        docket: coordinator.policy(at: Date()),
                        enabled: enforcementEnabled
                    )
                    try store.resolve(id: entry.id, result: response, at: Date())
                    browserLogger.info("work block \(response.decision, privacy: .public)")
                    continue
                }
                guard let destination = entry.request.destination else { continue }
                let result = await coordinator.review(
                    rawDestination: destination.origin + destination.path,
                    justification: entry.request.justification ?? "",
                    challengeAnswer: entry.request.challengeAnswer,
                    at: Date(), expectedSessionID: entry.request.sessionID,
                    requestIsFresh: { [store] in
                        entry
                            .isFresh(at: Date()) &&
                            (try? store.pending(at: Date()).contains { $0.id == entry.id }) == true
                    }
                )
                let response = Self.response(result)
                guard !stopped else { return }
                try publishPolicy(
                    docket: coordinator.policy(at: Date()),
                    enabled: enforcementEnabled
                )
                try store.resolve(id: entry.id, result: response, at: Date())
                let hostname = destination.reviewURL.host ?? ""
                let kind = response.scope?.kind.rawValue ?? "none"
                browserLogger
                    .info(
                        "\(hostname, privacy: .public) \(response.decision, privacy: .public) \(kind, privacy: .public)"
                    )
            }
        } catch {
            browserLogger.error("Browser request queue could not be processed.")
        }
    }

    /// Publishes what Chrome enforces: nothing while website limits are off,
    /// otherwise Docket's task policy merged with any running work block.
    private func publishPolicy(
        docket: BrowserPolicySnapshot?,
        enabled: Bool,
        at date: Date = Date()
    ) throws {
        let policy = enabled ? workBlocks.browserPolicy(from: docket, at: date) : nil
        // A new coordinator has no in-memory session. An outage or idle first
        // poll cannot prove that the signed session from the last run ended.
        // A stored work block policy needs no such proof: the engine knows.
        if policy == nil, enabled,
           !coordinator.hasConfirmedPolicyObservation,
           !coordinator.hasConfirmedRetainedSessionEnd,
           let stored = try store.readPolicy()?.policy,
           stored.workBlock == nil {
            return
        }
        try store.writePolicy(
            policy,
            retainedSessionIdentity: policy?.workBlock == nil
                ? coordinator.retainedSessionIdentity
                : nil,
            at: date
        )
        publishedWorkBlock = enabled ? workBlocks.currentPolicy(at: date) : nil
    }

    /// Chrome follows work blocks as they start, take a break and end, even
    /// when Docket is not connected. Called every second by the block tick.
    func refreshWorkBlockPolicy(at date: Date = Date()) {
        guard !stopped, acceptsPolicyCallbacks, enforcementEnabled,
              workBlocks.currentPolicy(at: date) != publishedWorkBlock else { return }
        do {
            try publishPolicy(docket: coordinator.policy(at: date), enabled: true, at: date)
        } catch {
            browserLogger.error("Browser policy snapshot could not be saved.")
        }
    }

    private func watchDirectory() {
        let descriptor = open(store.directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend], queue: .main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in await self?.processPending() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    private static func response(_ review: DocketDestinationReview) -> BrowserNativeReviewResult {
        switch review {
        case .grant(let reason, let scope): .init(decision: "grant", reason: reason, scope: scope)
        case .challenge(let reason, let question): .init(
                decision: "challenge",
                reason: reason,
                question: question
            )
        case .deny(let reason): .init(decision: "deny", reason: reason)
        }
    }
}
