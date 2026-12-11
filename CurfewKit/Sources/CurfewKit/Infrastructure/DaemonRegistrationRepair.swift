import Foundation

/// Serializes helper replacement without letting command producers outrun admission
/// or mistake launchd registration for an authenticated helper connection.
@MainActor
public final class DaemonRegistrationRepair {
    public enum State: Equatable, Sendable { case idle, repairing, ready, failed }
    public enum RepairError: Error { case alreadyRepairing }
    public typealias Step = @MainActor () async throws -> Void
    public private(set) var state: State = .idle

    /// One repair's steps, run in declaration order.
    public struct Steps {
        public let quiesce: Step
        public let admit: Step
        public let unregister: Step
        public let register: Step
        public let verify: Step
        public let resume: @MainActor () -> Void

        public init(
            quiesce: @escaping Step, admit: @escaping Step, unregister: @escaping Step,
            register: @escaping Step, verify: @escaping Step,
            resume: @escaping @MainActor () -> Void
        ) {
            self.quiesce = quiesce
            self.admit = admit
            self.unregister = unregister
            self.register = register
            self.verify = verify
            self.resume = resume
        }
    }

    public init() {}

    public func run(_ steps: Steps) async throws {
        guard state != .repairing else { throw RepairError.alreadyRepairing }
        state = .repairing
        do {
            try await steps.quiesce()
            try Task.checkCancellation()
            try await steps.admit()
            try Task.checkCancellation()
            try await steps.unregister()
            // Once removal has happened, attempt replacement even if the caller
            // cancelled meanwhile. Never activate producers for a cancelled run.
            try await steps.register()
            try Task.checkCancellation()
            try await steps.verify()
            try Task.checkCancellation()
            // An atomic MainActor commit cannot partially resume then throw.
            steps.resume()
            state = .ready
        } catch {
            state = .failed
            // Never resume producers after incomplete replacement or failed
            // authentication. The caller retains enrollment and durable state.
            throw error
        }
    }
}
