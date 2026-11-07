import Combine
import Foundation

/// The Docket operations needed to configure and check a personal time goal.
@MainActor
public protocol CommitmentDocketConnecting: AnyObject {
    func isConnected() throws -> Bool
    func connect(at date: Date) async throws
    func disconnect() async throws
    func categories(at date: Date) async throws -> DocketTimeCategories
    func readProgress(_ query: DocketTimeGoalQuery, at date: Date) async throws
        -> DocketTimeGoalProgress
}

/// Owns local time-goal drafts and reports the result of explicit progress checks.
@MainActor
public final class CommitmentSetupController: ObservableObject {
    @Published public private(set) var goals: [CommitmentTimeGoal] = []
    @Published public private(set) var categories: [DocketTimeCategories.Category] = []
    @Published public private(set) var categoriesTruncated = false
    @Published public private(set) var connected = false
    @Published public private(set) var busy = false
    @Published public private(set) var message: String?
    @Published public private(set) var evaluations: [UUID: CommitmentTimeGoal.Evaluation] = [:]

    private let store: CommitmentTimeGoalStore
    private let connection: any CommitmentDocketConnecting

    public init(store: CommitmentTimeGoalStore, connection: any CommitmentDocketConnecting) {
        self.store = store
        self.connection = connection
    }

    public func load() {
        do {
            goals = try store.load()
            connected = try connection.isConnected()
            message = nil
        } catch {
            message = "Curfew couldn’t load your commitments. Try again."
        }
    }

    public func connect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await connection.connect(at: Date())
            connected = true
        } catch {
            message = "Curfew couldn’t connect to Docket. Try again."
            return
        }
        do {
            try await loadCategories()
            message = nil
        } catch {
            message = "Curfew connected, but couldn’t load your Docket categories. Try again."
        }
    }

    public func disconnect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await connection.disconnect()
            connected = false
            categories = []
            categoriesTruncated = false
            evaluations = [:]
            message = nil
        } catch {
            message = "Curfew couldn’t disconnect Docket. Try again."
        }
    }

    public func refreshCategories() async {
        guard connected, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await loadCategories()
            message = nil
        } catch {
            message = "Curfew couldn’t load your Docket categories. Try again."
        }
    }

    private func loadCategories() async throws {
        let result = try await connection.categories(at: Date())
        categories = result.categories
        categoriesTruncated = result.truncated
    }

    @discardableResult
    public func save(_ goal: CommitmentTimeGoal, expectedRevision: Int?) -> Bool {
        do {
            try store.save(goal, expectedRevision: expectedRevision)
            goals = try store.load()
            evaluations.removeValue(forKey: goal.id)
            message = nil
            return true
        } catch {
            message = "Curfew couldn’t save this commitment. Reload it and try again."
            return false
        }
    }

    public func remove(_ goal: CommitmentTimeGoal) {
        do {
            try store.remove(id: goal.id, expectedRevision: goal.revision)
            goals = try store.load()
            evaluations.removeValue(forKey: goal.id)
            message = nil
        } catch {
            message = "Curfew couldn’t remove this commitment. Reload it and try again."
        }
    }

    public func check(
        _ goal: CommitmentTimeGoal,
        now: @escaping @MainActor () -> Date = Date.init
    ) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let reader = CommitmentTimeGoalReader { [connection] query in
                try await connection.readProgress(query, at: now())
            }
            let service = CommitmentTimeGoalService(store: store, reader: reader, now: now)
            evaluations[goal.id] = try await service.refresh(id: goal.id)
            message = nil
        } catch {
            evaluations.removeValue(forKey: goal.id)
            message = "Curfew couldn’t check progress in Docket. Try again."
        }
    }
}
