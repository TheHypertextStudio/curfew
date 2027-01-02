import CurfewKit
import Foundation

@MainActor
// swiftlint:disable:next type_body_length
final class DocketBrowserPolicyCoordinator {
    var onPolicyChanged: ((BrowserPolicySnapshot?) -> Void)?
    var onAuthenticatedPoll: ((Date) -> Void)?
    private(set) var hasConfirmedPolicyObservation = false
    private(set) var lastSuccessfulPoll: Date?
    private(set) var lastPollIsHealthy = false
    private(set) var retainedSessionIdentity: BrowserRetainedSessionIdentity?
    private(set) var hasConfirmedRetainedSessionEnd = false
    private let transport: any DocketMCPTransporting
    private let credentials: DocketCredentialStore
    private let oauth: any DocketOAuthAuthorizing
    private let auditLog: AuditLog?
    private var reducer: BrowserWorkSessionReducer
    private nonisolated(unsafe) var pollingTask: Task<Void, Never>?

    init(
        transport: (any DocketMCPTransporting)? = nil,
        credentials: DocketCredentialStore? = nil,
        oauth: (any DocketOAuthAuthorizing)? = nil,
        docketWebOrigin: URL = DocketServiceEndpoints.current.webOrigin,
        mappings: [WorkDestinationMapping] = [],
        auditLog: AuditLog? = nil
    ) {
        let credentials = credentials ?? DocketCredentialStore()
        self.transport = transport ?? DocketMCPHTTPTransport()
        self.credentials = credentials
        self.oauth = oauth ?? DocketOAuthClient(store: credentials, purpose: credentials.purpose)
        self.auditLog = auditLog
        self.reducer = .init(docketWebOrigin: docketWebOrigin, mappings: mappings)
    }

    deinit {
        pollingTask?.cancel()
    }

    var isAuthorized: Bool {
        do {
            return try credentials.load() != nil
        } catch {
            return false
        }
    }

    func readTimeGoalProgress(
        _ query: DocketTimeGoalQuery,
        at date: Date
    ) async throws -> DocketTimeGoalProgress {
        try await withAuthorizedAccess(at: date) { accessToken in
            try await self.transport.readTimeGoalProgress(query, accessToken: accessToken)
        }
    }

    func readDirective(at date: Date) async throws -> DocketDirective {
        try await withAuthorizedAccess(at: date) { accessToken in
            try await self.transport.readDirective(accessToken: accessToken)
        }
    }

    func acknowledgeDirective(
        _ acknowledgment: DocketDirectiveAcknowledgment,
        at date: Date
    ) async throws {
        try await withAuthorizedAccess(at: date) { accessToken in
            try await self.transport.acknowledgeDirective(acknowledgment, accessToken: accessToken)
        }
    }

    func policy(at date: Date) -> BrowserPolicySnapshot? {
        reducer.policy(at: date)
    }

    func pollInterval(at date: Date) -> TimeInterval {
        reducer.policy(at: date) == nil && retainedSessionIdentity == nil ? 30 : 5
    }

    func restoreRetainedSessionIdentity(_ identity: BrowserRetainedSessionIdentity) {
        guard reducer.currentSessionID() == nil else { return }
        retainedSessionIdentity = identity
    }

    func startPolling() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                await poll(at: now)
                let nanoseconds = UInt64(pollInterval(at: Date()) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    func poll(at date: Date) async {
        defer { onPolicyChanged?(reducer.policy(at: date)) }
        do {
            let priorTask = reducer.currentTask()
            let priorSessionID = reducer.currentSessionID()
            let work = try await withAuthorizedAccess(at: date) { accessToken in
                try await self.transport.readActiveWork(accessToken: accessToken)
            }
            lastSuccessfulPoll = date
            lastPollIsHealthy = true
            onAuthenticatedPoll?(date)
            if work.task != nil {
                hasConfirmedPolicyObservation = true
            }
            reducer.observe(work, receivedAt: date)
            updateRetainedSessionIdentity(for: work.task)
            try await reconcileRetainedTask(
                after: work,
                priorTask: priorTask,
                priorSessionID: priorSessionID,
                at: date
            )
        } catch {
            lastPollIsHealthy = false
            reducer.markDocketUnavailable(at: date)
        }
    }

    private func updateRetainedSessionIdentity(for task: DocketActiveWorkTask?) {
        guard let task else { return }
        if task.isTerminal {
            retainedSessionIdentity = nil
            hasConfirmedRetainedSessionEnd = true
        } else if let sessionID = reducer.currentSessionID() {
            retainedSessionIdentity = try? .validated(
                sessionID: sessionID,
                organizationID: task.organizationID,
                taskID: task.id
            )
            hasConfirmedRetainedSessionEnd = false
        }
    }

    private func reconcileRetainedTask(
        after work: DocketActiveWork,
        priorTask: DocketActiveWorkTask?,
        priorSessionID: UUID?,
        at date: Date
    ) async throws {
        guard work.task == nil else { return }
        let identity = retainedSessionIdentity ?? priorTask.flatMap { task in
            guard let priorSessionID else { return nil }
            return try? BrowserRetainedSessionIdentity.validated(
                sessionID: priorSessionID,
                organizationID: task.organizationID,
                taskID: task.id
            )
        }
        guard let identity else { return }
        let state = try await withAuthorizedAccess(at: date) { accessToken in
            try await self.transport.readTaskState(
                organizationID: identity.organizationID,
                taskID: identity.taskID,
                accessToken: accessToken
            )
        }
        guard state.taskID == identity.taskID else {
            throw DocketClientError.invalidResponse
        }
        if state.isTerminal {
            if priorSessionID == identity.sessionID {
                reducer.observeTaskState(
                    sessionID: identity.sessionID,
                    taskID: state.taskID,
                    stateType: state.stateType,
                    archivedAt: state.archivedAt
                )
            }
            retainedSessionIdentity = nil
            hasConfirmedRetainedSessionEnd = true
        } else {
            retainedSessionIdentity = identity
            hasConfirmedRetainedSessionEnd = false
        }
    }

    func connect(at date: Date) async throws {
        let tokens = try await oauth.connect(at: date)
        try credentials.save(tokens)
        await poll(at: date)
    }

    func disconnect(at date: Date) async throws {
        try credentials.clear()
        await transport.resetSession()
        lastPollIsHealthy = false
        reducer.markDocketUnavailable(at: date)
        onPolicyChanged?(reducer.policy(at: date))
    }

    var canBeginBreak: Bool {
        reducer.canBeginBreak
    }

    @discardableResult
    func beginBreak(at date: Date) -> Bool {
        let didBegin = reducer.beginBreak(at: date)
        if didBegin {
            onPolicyChanged?(reducer.policy(at: date))
        }
        return didBegin
    }

    func replaceMappings(_ mappings: [WorkDestinationMapping], at date: Date) {
        reducer.replaceMappings(mappings)
        onPolicyChanged?(reducer.policy(at: date))
    }

    #if DEBUG
        func seedDemo(_ work: DocketActiveWork, at date: Date) {
            reducer.observe(work, receivedAt: date)
            lastSuccessfulPoll = date
            lastPollIsHealthy = true
            hasConfirmedPolicyObservation = work.task != nil
            onPolicyChanged?(reducer.policy(at: date))
        }
    #endif

    func review(
        rawDestination: String,
        justification: String,
        challengeAnswer: String?,
        at date: Date,
        expectedSessionID: UUID? = nil,
        requestIsFresh: () -> Bool = { true }
    ) async -> DocketDestinationReview {
        defer { onPolicyChanged?(reducer.policy(at: date)) }
        guard let destination = try? NormalizedHTTPDestination(rawDestination),
              let sessionID = reducer.policy(at: date)?.sessionID,
              expectedSessionID == nil || expectedSessionID == sessionID,
              requestIsFresh(),
              let task = reducer.currentTask(),
              reducer.canReview(destination, at: date)
        else { return .deny(reason: "This destination cannot be reviewed now.") }
        let input = DocketDestinationReviewInput(
            organizationID: task.organizationID,
            taskID: task.id,
            destination: .init(origin: destination.origin, path: destination.path),
            justification: justification,
            challengeAnswer: challengeAnswer
        )
        do {
            let result = try await withAuthorizedAccess(at: date) { accessToken in
                try await self.transport.reviewDestination(input, accessToken: accessToken)
            }
            guard reducer.policy(at: date)?.sessionID == sessionID else {
                return .deny(reason: "Work changed while Docket reviewed this destination.")
            }
            guard requestIsFresh() else {
                return .deny(reason: "The destination request expired during review.")
            }
            switch result {
            case .grant(_, let scope):
                guard reducer.grant(scope, for: destination, at: date) else {
                    reducer.deny(destination, at: date)
                    return .deny(reason: "Docket returned an invalid destination scope.")
                }
            case .deny:
                reducer.deny(destination, at: date)
            case .challenge:
                break
            }
            recordAcceptedReview(result, destination: destination, at: date)
            return result
        } catch {
            guard reducer.policy(at: date)?.sessionID == sessionID else {
                return .deny(reason: "Work changed while Docket reviewed this destination.")
            }
            reducer.deny(destination, at: date)
            return .deny(reason: "Docket could not review this destination.")
        }
    }

    private func validAccessToken(at date: Date) async throws -> String {
        if let tokens = try credentials.load(), tokens.expiresAt > date.addingTimeInterval(30) {
            return tokens.accessToken
        }
        return try await oauth.refresh(now: date).accessToken
    }

    private func withAuthorizedAccess<Value>(
        at date: Date,
        operation: (String) async throws -> Value
    ) async throws -> Value {
        let accessToken = try await validAccessToken(at: date)
        do {
            return try await operation(accessToken)
        } catch DocketClientError.unauthorized {
            await transport.resetSession()
            let freshToken = try await oauth.refresh(now: date).accessToken
            return try await operation(freshToken)
        }
    }
}

private extension DocketBrowserPolicyCoordinator {
    func recordAcceptedReview(
        _ result: DocketDestinationReview,
        destination: NormalizedHTTPDestination,
        at date: Date
    ) {
        let decision: String
        let scopeKind: String
        switch result {
        case .grant(_, let scope):
            decision = "grant"
            scopeKind = scope.kind.rawValue
        case .challenge:
            decision = "challenge"
            scopeKind = "none"
        case .deny:
            decision = "deny"
            scopeKind = "none"
        }
        (auditLog ?? AuditLog.shared).emit(
            .browserDestinationReviewed,
            actor: .app,
            detail: [
                "hostname": .string(destination.reviewURL.host ?? ""),
                "decision": .string(decision),
                "scopeKind": .string(scopeKind)
            ],
            at: date
        )
    }
}
