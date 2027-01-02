import CurfewKit
import Foundation

/// Keeps the Journal and the Curfew Account in agreement about early unlocks.
/// The override log stays the source for the ones confirmed on this Mac.
@MainActor
extension CurfewAppModel {
    /// Stores what other devices recorded, then publishes what the account lacks,
    /// which is also how the unlocks from before this feature are copied over.
    func reconcileUnlocks(with snapshot: AccountUnlockSnapshot) {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        let local = overrideEvents.map(EarlyUnlock.init)
        let localIDs = Set(local.map(\.id))
        let store = reflectionState.syncedUnlocks
        store.merge(
            snapshot.unlocks.filter { !localIDs.contains($0.id) },
            keepingSince: currentTime.addingTimeInterval(-Self.activityRetentionSeconds)
        )
        runtimeState.journalRevision += 1
        accountSyncEngine.publishUnlocks(
            (local + store.recordedHere).filter { !snapshot.recordIDs.contains($0.id) },
            enrollment: enrollment
        )
    }

    /// Sends an override confirmed on this Mac to the account.
    func publishUnlock(for event: OverrideEvent) {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        accountSyncEngine.publishUnlocks([EarlyUnlock(event)], enrollment: enrollment)
    }

    /// Records an unlock the web or an assistant made here, once, however often
    /// the account repeats it.
    func recordRemoteUnlock(_ override: AccountRemoteOverride) {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment,
              let unlock = EarlyUnlock(override, deviceID: enrollment.deviceID),
              reflectionState.syncedUnlocks.record(unlock)
        else { return }
        runtimeState.journalRevision += 1
        accountSyncEngine.publishUnlocks([unlock], enrollment: enrollment)
    }

    /// Records an emergency release made from a terminal during `lockout`, once.
    /// The command also runs when Curfew does not, so this reads the release
    /// file instead of being told. A release from the account is left out,
    /// because ``recordRemoteUnlock(_:)`` already has it.
    func recordEmergencyRelease(during lockout: LockoutDeadlineRecord) {
        guard !isDemoSession,
              let release = protectedWork.breakGlass.activeRelease(
                  now: currentTime, issuedAfter: lockout.lockoutStartedAt
              ),
              release.issuedBy != BreakGlassStore.coordinatorIssuer
        else { return }
        let unlock = EarlyUnlock(release)
        guard reflectionState.syncedUnlocks.record(unlock),
              let enrollment = settings.accountSync.enrollment
        else {
            runtimeState.journalRevision += 1
            return
        }
        runtimeState.journalRevision += 1
        accountSyncEngine.publishUnlocks([unlock], enrollment: enrollment)
    }

    /// Stops the reason field at the longest reason the shared history accepts.
    func limitOverrideReasonDraft() {
        let limited = UnlockReason.limitTyped(overrideReasonDraft)
        if limited != overrideReasonDraft {
            overrideReasonDraft = limited
        }
    }
}
