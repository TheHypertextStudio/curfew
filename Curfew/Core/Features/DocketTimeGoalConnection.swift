import CurfewKit
import Foundation

/// A separate Docket connection for time categories and goal progress.
@MainActor
final class DocketTimeGoalConnection: CommitmentDocketConnecting {
    private let credentials: DocketCredentialStore
    private let oauth: any DocketOAuthAuthorizing
    private let transport: any DocketMCPTransporting

    init(
        transport: (any DocketMCPTransporting)? = nil,
        credentials: DocketCredentialStore? = nil,
        oauth: (any DocketOAuthAuthorizing)? = nil
    ) {
        let credentials = credentials ?? DocketCredentialStore(purpose: .timeProgress)
        precondition(credentials.purpose == .timeProgress)
        self.credentials = credentials
        self.oauth = oauth ?? DocketOAuthClient(store: credentials, purpose: .timeProgress)
        self.transport = transport ?? DocketMCPHTTPTransport()
    }

    func isConnected() throws -> Bool {
        try credentials.load() != nil
    }

    func connect(at date: Date) async throws {
        let tokens = try await oauth.connect(at: date)
        try credentials.save(tokens)
    }

    func disconnect() async throws {
        try credentials.clear()
        await transport.resetSession()
    }

    func categories(at date: Date) async throws -> DocketTimeCategories {
        try await withAccess(at: date) { token in
            try await self.transport.readTimeGoalCategories(accessToken: token)
        }
    }

    func read(_ goal: CommitmentTimeGoal, at date: Date) async throws
        -> CommitmentTimeGoal.Observation? {
        let reader = CommitmentTimeGoalReader { [self] query in
            try await readProgress(query, at: date)
        }
        return try await reader.read(goal, at: date)
    }

    func service(
        store: CommitmentTimeGoalStore,
        now: @escaping @MainActor () -> Date = Date.init
    ) -> CommitmentTimeGoalService {
        let reader = CommitmentTimeGoalReader { [self] query in
            try await readProgress(query, at: now())
        }
        return CommitmentTimeGoalService(store: store, reader: reader, now: now)
    }

    func readProgress(_ query: DocketTimeGoalQuery, at date: Date) async throws
        -> DocketTimeGoalProgress {
        try await withAccess(at: date) { token in
            try await self.transport.readTimeGoalProgress(query, accessToken: token)
        }
    }

    private func withAccess<Value>(
        at date: Date,
        operation: (String) async throws -> Value
    ) async throws -> Value {
        let accessToken: String = if let tokens = try credentials.load(),
                                     tokens.expiresAt > date.addingTimeInterval(30) {
            tokens.accessToken
        } else {
            try await oauth.refresh(now: date).accessToken
        }
        do {
            return try await operation(accessToken)
        } catch DocketClientError.unauthorized {
            await transport.resetSession()
            let refreshed = try await oauth.refresh(now: date)
            return try await operation(refreshed.accessToken)
        }
    }
}
