import Foundation

/// Prepares one authorized occurrence for publication after an explicit share action.
@MainActor
public final class CommitmentSharingCoordinator {
    public enum Outcome: Equatable { case queued, alreadyPrepared }
    public enum SharingError: Error { case changed, notQueued }

    private let goals: CommitmentTimeGoalStore
    private let occurrences: CommitmentOccurrenceStore
    private let outbox: EncryptedRecordOutbox
    private let now: () -> Date

    public init(
        goals: CommitmentTimeGoalStore, occurrences: CommitmentOccurrenceStore,
        outbox: EncryptedRecordOutbox, now: @escaping () -> Date = Date.init
    ) {
        self.goals = goals
        self.occurrences = occurrences
        self.outbox = outbox
        self.now = now
    }

    public func share(
        goal: CommitmentTimeGoal, writerDeviceID: UUID,
        publish: (CommitmentOccurrenceStore.Occurrence) throws -> Void
    ) throws -> Outcome {
        guard outbox.writerDeviceID == writerDeviceID,
              try goals.load().contains(goal),
              let window = goal.schedule.currentOrNextOccurrence(at: now())
        else { throw SharingError.changed }
        let occurrence = try occurrences.activate(
            goalID: goal.id, revision: goal.revision, startsAt: window.startsAt,
            endsAt: window.endsAt, verifierDeviceID: writerDeviceID
        )
        if try outbox.hasVersionedRecord(occurrence.occurrenceID) {
            return .alreadyPrepared
        }
        let wasAuthorized = occurrence.verificationAuthorized
        if !wasAuthorized {
            try occurrences.setVerificationAuthorized(true, occurrenceID: occurrence.occurrenceID)
        }
        do {
            guard let current = try occurrences.load().first(where: {
                $0.occurrenceID == occurrence.occurrenceID && $0.verificationAuthorized
            }) else { throw SharingError.changed }
            try publish(current)
            guard try outbox.hasVersionedRecord(occurrence.occurrenceID)
            else { throw SharingError.notQueued }
            return .queued
        } catch {
            if !wasAuthorized {
                try occurrences.setVerificationAuthorized(
                    false,
                    occurrenceID: occurrence.occurrenceID
                )
            }
            throw error
        }
    }
}
