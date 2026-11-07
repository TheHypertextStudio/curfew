import Foundation

/// Sends one writer's queued records in counter order.
@MainActor
public final class EncryptedRecordOutboxSender {
    public enum SenderError: Error { case alreadyFlushing }
    private let outbox: EncryptedRecordOutbox
    private var isFlushing = false

    public init(outbox: EncryptedRecordOutbox) {
        self.outbox = outbox
    }

    /// `send` returns only after the coordinator accepts the exact entry.
    public func flush(
        send: @MainActor (EncryptedRecordOutbox.Entry) async throws
            -> Void
    ) async throws {
        guard !isFlushing else { throw SenderError.alreadyFlushing }
        isFlushing = true
        defer { isFlushing = false }
        while let entry = try outbox.pending().first {
            try Task.checkCancellation()
            try await send(entry)
            try Task.checkCancellation()
            try outbox.acknowledge(entry)
        }
    }
}
