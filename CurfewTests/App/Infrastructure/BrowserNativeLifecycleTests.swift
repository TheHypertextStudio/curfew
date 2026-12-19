@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

// swiftlint:disable file_length

@MainActor
struct BrowserNativeLifecycleTests {
    @Test func uninstallRevokesAWaitingHostAndPreservesOtherFlavor() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let executable = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/studio.hypertext.curfew.browser")
        let id = BrowserNativeInstallation.developmentExtensionID
        let other: CurfewFlavor = CurfewFlavor.current == .development ? .production : .development
        let otherManifest = try BrowserNativeInstallation.install(
            extensionID: id,
            executable: executable,
            home: home,
            flavor: other
        )
        let otherData = try Data(contentsOf: otherManifest)
        _ = try BrowserNativeInstallation.install(
            extensionID: id,
            executable: executable,
            home: home
        )
        let directory = BrowserNativeInstallation.browserDirectory(home: home, flavor: .current)
        let store = BrowserNativeStore(directory: directory)
        let request = try BrowserNativeRequest.decode(Data("""
        {"schemaVersion":"browser-host/1","requestId":"live","type":"review_destination",
        "sessionId":"00000000-0000-0000-0000-000000000001",
        "destination":{"origin":"https://example.com","path":"/"},"justification":"I need this reference for work."}
        """.utf8))
        let host = BrowserNativeHost(store: store, callerOrigin: "test", reviewTimeout: 55)
        let waiting = Task.detached { await host.handle(request) }
        try waitForPendingRequest(store)
        let outcome = UninstallCoordinator.performUninstall(
            home: home,
            defaultsSuiteName: "studio.hypertext.curfew.tests.\(UUID().uuidString)",
            unregisterServices: { [] },
            eraseKeychainService: { _ in }
        )
        #expect(outcome.allSucceeded)
        let response = await waiting.value
        #expect(response.error == "host_unavailable")
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        #expect(try Data(contentsOf: otherManifest) == otherData)
        let otherStore = BrowserNativeStore(directory: BrowserNativeInstallation.browserDirectory(
            home: home,
            flavor: other
        ))
        #expect(try otherStore.isActive())
    }

    private func waitForPendingRequest(_ store: BrowserNativeStore) throws {
        // Blocks the main actor on purpose. The host drops the request after
        // 55 seconds, and an awaited poll on a loaded runner lost that whole
        // window to other main-actor tests. Blocking keeps this check and the
        // uninstall after it in one main-actor turn, while the host runs off
        // the main actor. The deadline only stops a hang.
        let deadline = ContinuousClock.now.advanced(by: .seconds(300))
        var waiting = try store.pending(at: Date()).count
        while waiting == 0, ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.005)
            waiting = try store.pending(at: Date()).count
        }
        try #require(waiting == 1)
    }

    @Test func failedFirstPollPreservesSignedPolicyAcrossRuntimeRestart() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let now = Date(timeIntervalSince1970: 1_788_537_600)
        let policy = BrowserPolicySnapshot(
            schemaVersion: "browser-policy/1", sessionID: UUID(),
            task: .init(id: "task", title: "Finish the task"), tracking: .running,
            scopes: [], grants: [], breakEndsAt: nil,
            connectionIsHealthy: false, generatedAt: now
        )
        try store.writePolicy(policy, at: now)
        let runtime = BrowserNativeRuntime(
            store: store,
            coordinator: DocketBrowserPolicyCoordinator(
                credentials: DocketCredentialStore(secretStore: EmptyBrowserCredentials())
            )
        )
        runtime.configureEnforcementForStartup(true)
        await runtime.coordinator.poll(at: now)
        let host = BrowserNativeHost(store: store, callerOrigin: "test")
        let request = try BrowserNativeRequest.decode(Data(
            #"{"schemaVersion":"browser-host/1","requestId":"restart","type":"get_policy"}"#.utf8
        ))
        let response = await host.handle(request)
        #expect(response.policy?.sessionID == policy.sessionID)
        #expect(response.policy?.connectionIsHealthy == false)
    }

    @Test(arguments: ["completed", "canceled"])
    func restartIdlePollClearsACompletedOrCanceledRetainedTask(stateType: String) async throws {
        let fixture = try RestartBrowserFixture(
            taskState: .init(
                taskID: "task-retained",
                stateType: stateType,
                observedAt: Date(timeIntervalSince1970: 1_788_537_605)
            )
        )
        defer { fixture.cleanUp() }

        await fixture.poll()

        #expect(try fixture.store.readPolicy()?.policy == nil)
        #expect(await fixture.transport.taskReads == ["org-retained/task-retained"])
    }

    @Test func restartIdlePollClearsAnArchivedRetainedTask() async throws {
        let fixture = try RestartBrowserFixture(
            taskState: .init(
                taskID: "task-retained",
                stateType: "started",
                archivedAt: Date(timeIntervalSince1970: 1_788_537_605),
                observedAt: Date(timeIntervalSince1970: 1_788_537_605)
            )
        )
        defer { fixture.cleanUp() }

        await fixture.poll()

        #expect(try fixture.store.readPolicy()?.policy == nil)
        #expect(await fixture.transport.taskReads == ["org-retained/task-retained"])
    }

    @Test func restartIdlePollKeepsANonterminalRetainedTaskFailClosed() async throws {
        let fixture = try RestartBrowserFixture(taskState: .init(
            taskID: "task-retained",
            stateType: "started",
            observedAt: Date(timeIntervalSince1970: 1_788_537_605)
        ))
        defer { fixture.cleanUp() }

        await fixture.poll()

        #expect(try fixture.store.readPolicy()?.policy?.sessionID == fixture.sessionID)
        #expect(await fixture.transport.taskReads == ["org-retained/task-retained"])
    }

    @Test(arguments: [DocketClientError.unavailable, .unauthorized])
    func restartTaskReadFailureKeepsTheRetainedPolicy(error: DocketClientError) async throws {
        let fixture = try RestartBrowserFixture(taskStateError: error)
        defer { fixture.cleanUp() }

        await fixture.poll()

        #expect(try fixture.store.readPolicy()?.policy?.sessionID == fixture.sessionID)
        let expectedReadCount = error == .unauthorized ? 2 : 1
        #expect(await fixture.transport.taskReads.count == expectedReadCount)
    }

    @Test func oldSignedPolicyWithoutSessionIdentityRemainsFailClosed() async throws {
        let fixture = try RestartBrowserFixture(includeIdentity: false)
        defer { fixture.cleanUp() }

        await fixture.poll()

        #expect(try fixture.store.readPolicy()?.policy?.sessionID == fixture.sessionID)
        #expect(await fixture.transport.taskReads.isEmpty)
    }

    @Test func stoppedRuntimeDoesNotRecreateUninstalledState() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = BrowserNativeRuntime(store: BrowserNativeStore(directory: directory))
        runtime.stop()
        await runtime.processPending()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func disablingEnforcementClearsAndReenablingRestoresTheRetainedPolicy() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let now = Date(timeIntervalSince1970: 1_788_537_600)
        let credentials = DocketCredentialStore(secretStore: FixedBrowserCredentials(now: now))
        let coordinator = DocketBrowserPolicyCoordinator(
            transport: ActiveBrowserTransport(now: now),
            credentials: credentials
        )
        let runtime = BrowserNativeRuntime(store: store, coordinator: coordinator)
        try runtime.setEnforcementEnabled(true, at: now)
        await coordinator.poll(at: now)
        let sessionID = try #require(try store.readPolicy()?.policy?.sessionID)

        try runtime.setEnforcementEnabled(false, at: now.addingTimeInterval(1))
        #expect(try store.readPolicy()?.policy == nil)

        try runtime.setEnforcementEnabled(true, at: now.addingTimeInterval(2))
        #expect(try store.readPolicy()?.policy?.sessionID == sessionID)
    }

    @Test func aBlockWithoutDocketReachesChromeAndLeavesWithIt() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let now = Date(timeIntervalSince1970: 1_788_537_600)
        let workBlocks = WorkBlockCoordinator(store: WorkBlockStore(
            directory: directory.appendingPathComponent("blocks", isDirectory: true)
        ))
        let runtime = BrowserNativeRuntime(
            store: store,
            coordinator: DocketBrowserPolicyCoordinator(
                credentials: DocketCredentialStore(secretStore: EmptyBrowserCredentials())
            ),
            workBlocks: workBlocks
        )
        try runtime.setEnforcementEnabled(true, at: now)
        #expect(try store.readPolicy()?.policy == nil)

        let profile = WorkBlockProfile(name: "Writing")
        workBlocks.saveProfile(profile)
        workBlocks.startManualBlock(profile: profile, minutes: 25, at: now)
        runtime.refreshWorkBlockPolicy(at: now.addingTimeInterval(1))
        let policy = try #require(try store.readPolicy()?.policy)
        #expect(policy.workBlock?.title == "Writing")
        #expect(policy.scopes.isEmpty)

        // Nothing changed, so Chrome is not asked to rebuild its rules.
        let revision = try store.readPolicy()?.revision
        runtime.refreshWorkBlockPolicy(at: now.addingTimeInterval(2))
        #expect(try store.readPolicy()?.revision == revision)

        runtime.refreshWorkBlockPolicy(at: now.addingTimeInterval(26 * 60))
        #expect(try store.readPolicy()?.policy == nil)
    }

    @Test func aBlockLeavesChromeAloneWhileWebsiteLimitsAreOff() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let now = Date(timeIntervalSince1970: 1_788_537_600)
        let workBlocks = WorkBlockCoordinator(store: WorkBlockStore(
            directory: directory.appendingPathComponent("blocks", isDirectory: true)
        ))
        let runtime = BrowserNativeRuntime(
            store: store,
            coordinator: DocketBrowserPolicyCoordinator(
                credentials: DocketCredentialStore(secretStore: EmptyBrowserCredentials())
            ),
            workBlocks: workBlocks
        )
        try runtime.setEnforcementEnabled(false, at: now)
        let profile = WorkBlockProfile(name: "Writing")
        workBlocks.startManualBlock(profile: profile, minutes: 25, at: now)
        runtime.refreshWorkBlockPolicy(at: now.addingTimeInterval(1))
        #expect(try store.readPolicy()?.policy == nil)
    }

    @Test func disabledEnforcementStaysClearedAfterAQueuedReview() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let now = Date()
        let coordinator = DocketBrowserPolicyCoordinator(
            transport: ActiveBrowserTransport(now: now),
            credentials: DocketCredentialStore(secretStore: FixedBrowserCredentials(now: now))
        )
        let runtime = BrowserNativeRuntime(store: store, coordinator: coordinator)
        await coordinator.poll(at: now)
        let sessionID = try #require(coordinator.policy(at: now)?.sessionID)
        let request = try BrowserNativeRequest.decode(Data("""
        {"schemaVersion":"browser-host/1","requestId":"disabled","type":"review_destination",
        "sessionId":"\(sessionID.uuidString)","destination":{"origin":"https://example.com",
        "path":"/"},"justification":"review while disabled"}
        """.utf8))
        _ = try store.enqueue(request, at: now)
        try runtime.setEnforcementEnabled(false, at: now)

        await runtime.processPending()

        #expect(try store.readPolicy()?.policy == nil)
    }

    @Test func uninstallRemovesBrowserManifestAndSignedState() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let executable = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/studio.hypertext.curfew.browser")
        let manifest = try BrowserNativeInstallation.install(
            extensionID: BrowserNativeInstallation.developmentExtensionID,
            executable: executable,
            home: home
        )
        let directory = home
            .appendingPathComponent(
                "Library/Application Support/Curfew\(CurfewFlavor.current.storageDisplaySuffix)/browser"
            )
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        try store.writePolicy(nil, at: Date())
        let outcome = UninstallCoordinator.performUninstall(
            home: home,
            defaultsSuiteName: "studio.hypertext.curfew.tests.\(UUID().uuidString)",
            unregisterServices: { [] },
            eraseKeychainService: { _ in }
        )
        #expect(outcome.allSucceeded)
        #expect(!FileManager.default.fileExists(atPath: manifest.path))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func queuedReviewGetsResolvedWithoutPersistingPrivateAnswers() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BrowserNativeStore(directory: directory)
        try store.activate()
        let data = Data("""
        {"schemaVersion":"browser-host/1","requestId":"one","type":"review_destination",
        "sessionId":"00000000-0000-0000-0000-000000000001",
        "destination":{"origin":"https://example.com","path":"/private"},
        "justification":"I need this reference for the active task."}
        """.utf8)
        let id = try store.enqueue(BrowserNativeRequest.decode(data), at: Date())
        let runtime = BrowserNativeRuntime(
            store: store,
            coordinator: DocketBrowserPolicyCoordinator()
        )
        await runtime.processPending()
        let entry = try #require(try store.response(id: id))
        #expect(entry.result?.decision == "deny")
        #expect(entry.request.justification == nil)
        #expect(entry.request.challengeAnswer == nil)
    }
}

@MainActor
private final class RestartBrowserFixture {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let now = Date(timeIntervalSince1970: 1_788_537_600)
    let sessionID = UUID()
    let store: BrowserNativeStore
    let transport: RestartBrowserTransport
    let coordinator: DocketBrowserPolicyCoordinator
    let runtime: BrowserNativeRuntime

    init(
        taskState: DocketTaskStateObservation? = nil,
        taskStateError: DocketClientError? = nil,
        includeIdentity: Bool = true
    ) throws {
        let store = BrowserNativeStore(directory: directory)
        self.store = store
        try store.activate()
        let policy = try BrowserPolicySnapshot(
            schemaVersion: "browser-policy/1",
            sessionID: sessionID,
            task: .init(id: "task-retained", title: "Retained task"),
            tracking: .idle,
            scopes: [],
            grants: [.init(
                scope: BrowserDestinationScope.validatedOrigin("https://granted.example"),
                expiresAt: now.addingTimeInterval(1800)
            )],
            breakEndsAt: nil,
            connectionIsHealthy: false,
            generatedAt: now
        )
        let identity = includeIdentity
            ? try BrowserRetainedSessionIdentity.validated(
                sessionID: sessionID,
                organizationID: "org-retained",
                taskID: "task-retained"
            )
            : nil
        try store.writePolicy(policy, retainedSessionIdentity: identity, at: now)
        let transport = RestartBrowserTransport(
            activeWork: DocketActiveWork(
                observedAt: now.addingTimeInterval(5),
                tracking: .idle,
                recordID: nil,
                task: nil
            ),
            taskState: taskState,
            taskStateError: taskStateError
        )
        self.transport = transport
        let credentials = DocketCredentialStore(secretStore: FixedBrowserCredentials(now: now))
        let coordinator = DocketBrowserPolicyCoordinator(
            transport: transport,
            credentials: credentials,
            oauth: RestartBrowserOAuth(now: now),
            docketWebOrigin: DocketServiceEndpoints.production.webOrigin
        )
        self.coordinator = coordinator
        let runtime = BrowserNativeRuntime(store: store, coordinator: coordinator)
        self.runtime = runtime
        try runtime.setEnforcementEnabled(true, at: now)
    }

    func poll() async {
        await coordinator.poll(at: now.addingTimeInterval(5))
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}

private actor RestartBrowserTransport: DocketMCPTransporting {
    let activeWork: DocketActiveWork
    let taskState: DocketTaskStateObservation?
    let taskStateError: DocketClientError?
    private(set) var taskReads: [String] = []

    init(
        activeWork: DocketActiveWork,
        taskState: DocketTaskStateObservation?,
        taskStateError: DocketClientError?
    ) {
        self.activeWork = activeWork
        self.taskState = taskState
        self.taskStateError = taskStateError
    }

    func readActiveWork(accessToken _: String) async throws -> DocketActiveWork {
        activeWork
    }

    func readTaskState(
        organizationID: String,
        taskID: String,
        accessToken _: String
    ) async throws -> DocketTaskStateObservation {
        taskReads.append("\(organizationID)/\(taskID)")
        if let taskStateError {
            throw taskStateError
        }
        return try #require(taskState)
    }

    func reviewDestination(
        _: DocketDestinationReviewInput,
        accessToken _: String
    ) async throws -> DocketDestinationReview {
        throw DocketClientError.unavailable
    }
}

@MainActor
private final class RestartBrowserOAuth: DocketOAuthAuthorizing {
    let tokens: DocketOAuthTokens

    init(now: Date) {
        self.tokens = .init(
            accessToken: "fresh-access",
            refreshToken: "fresh-refresh",
            expiresAt: now.addingTimeInterval(3600)
        )
    }

    func connect(at _: Date) async throws -> DocketOAuthTokens {
        tokens
    }

    func refresh(now _: Date) async throws -> DocketOAuthTokens {
        tokens
    }
}

@MainActor
private final class EmptyBrowserCredentials: AccountSecretStoring {
    func data(for _: String) throws -> Data? {
        nil
    }

    func save(_: Data, for _: String) throws {}
    func delete(_: String) throws {}
}

@MainActor
private final class FixedBrowserCredentials: AccountSecretStoring {
    private var values: [String: Data]

    init(now: Date) {
        self.values = [
            DocketCredentialStore.accessTokenAccount: Data("access".utf8),
            DocketCredentialStore.refreshTokenAccount: Data("refresh".utf8),
            DocketCredentialStore.expirationAccount: Data(
                String(now.addingTimeInterval(3600).timeIntervalSince1970).utf8
            )
        ]
    }

    func data(for account: String) throws -> Data? {
        values[account]
    }

    func save(_ data: Data, for account: String) throws {
        values[account] = data
    }

    func delete(_ account: String) throws {
        values[account] = nil
    }
}

private actor ActiveBrowserTransport: DocketMCPTransporting {
    let now: Date

    init(now: Date) {
        self.now = now
    }

    func readActiveWork(accessToken _: String) async throws -> DocketActiveWork {
        DocketActiveWork(
            observedAt: now,
            tracking: .running,
            recordID: "record-1",
            task: .init(
                id: "task-lvbt",
                organizationID: "org-lvbt",
                title: "Complete LVBT social strategy",
                description: nil,
                stateType: "started",
                workspace: .init(id: "workspace-lvbt", name: "LVBT"),
                project: nil,
                labels: [],
                references: []
            )
        )
    }

    func readTaskState(
        organizationID _: String,
        taskID _: String,
        accessToken _: String
    ) async throws -> DocketTaskStateObservation {
        throw DocketClientError.unavailable
    }

    func reviewDestination(
        _: DocketDestinationReviewInput,
        accessToken _: String
    ) async throws -> DocketDestinationReview {
        .deny(reason: "Not used by this test.")
    }
}
