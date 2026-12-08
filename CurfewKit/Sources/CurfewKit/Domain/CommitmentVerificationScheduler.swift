import Foundation

/// Selects authorized windows for periodic verification without activating drafts.
@MainActor
public final class CommitmentVerificationScheduler {
    private struct Attempt {
        let date: Date
        let interval: TimeInterval
        let failed: Bool
    }

    private let occurrences: CommitmentOccurrenceStore
    private var attempts: [UUID: Attempt] = [:]

    public init(occurrences: CommitmentOccurrenceStore = CommitmentOccurrenceStore()) {
        self.occurrences = occurrences
    }

    /// Returns the number of active occurrences whose last check failed.
    public func refresh(
        deviceID: UUID, at now: Date, publish: (UUID) async throws -> Void
    ) async throws -> Int {
        let active = try occurrences.load().filter {
            $0.verificationAuthorized && $0.verifierDeviceID == deviceID &&
                now >= $0.startsAt && now < $0.endsAt
        }
        let ids = Set(active.map(\.occurrenceID))
        attempts = attempts.filter { ids.contains($0.key) }
        var failures = 0
        for occurrence in active {
            try Task.checkCancellation()
            if let previous = attempts[occurrence.occurrenceID], now >= previous.date,
               now.timeIntervalSince(previous.date) < previous.interval {
                if previous.failed {
                    failures += 1
                }
                continue
            }
            do {
                try await publish(occurrence.occurrenceID)
                try Task.checkCancellation()
                attempts[occurrence.occurrenceID] = Attempt(date: now, interval: 300, failed: false)
            } catch is CancellationError {
                throw CancellationError()
            } catch EncryptedRecordOutbox.OutboxError.pendingRecord {
                // Docket answered, but the older result has not reached the
                // coordinator yet. Retry on the next sync pass rather than
                // backing off a minute, so the newer reading follows quickly.
                failures += 1
                attempts[occurrence.occurrenceID] = Attempt(date: now, interval: 15, failed: true)
            } catch {
                failures += 1
                attempts[occurrence.occurrenceID] = Attempt(date: now, interval: 60, failed: true)
            }
        }
        return failures
    }
}
