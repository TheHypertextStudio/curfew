import CurfewKit
import Foundation

/// Keeps the Journal and the Curfew Account in agreement about reflections and
/// about the checkpoints other devices ask.
@MainActor
extension CurfewAppModel {
    /// Stores what the account has and this Mac lacks, then publishes the reverse.
    func reconcileCheckpoints(with snapshot: AccountCheckpointSnapshot) {
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        let cutoff = currentTime.addingTimeInterval(-Self.activityRetentionSeconds)
        let recorder = reflectionState.recorder
        let local = recorder.reflections(in: cutoff ... .distantFuture)
        let localIDs = Set(local.map(\.id))

        var fromOtherDevices: [SyncedCheckpointEntry] = []
        for entry in snapshot.entries {
            if let reflection = CheckpointSyncCodec.reflection(from: entry) {
                if !localIDs.contains(reflection.id), reflection.timestamp >= cutoff {
                    recorder.record(reflection)
                }
            } else if let synced = SyncedCheckpointEntry(entry) {
                fromOtherDevices.append(synced)
            }
        }
        reflectionState.syncedCheckpoints.merge(fromOtherDevices, keepingSince: cutoff)
        runtimeState.journalRevision += 1

        accountSyncEngine.publishReflections(
            local.filter { !snapshot.recordIDs.contains($0.id) }, enrollment: enrollment
        )
    }

    /// Records a reflection made on this Mac and sends it to the account.
    func recordAndPublish(_ reflection: Reflection) {
        reflectionState.recorder.record(reflection)
        runtimeState.journalRevision += 1
        guard !isDemoSession, let enrollment = settings.accountSync.enrollment else { return }
        accountSyncEngine.publishReflections([reflection], enrollment: enrollment)
    }
}
