import CurfewKit
import Foundation
import Observation
import OSLog

private let workBlockLogger = Logger(subsystem: "studio.hypertext.curfew", category: "work-blocks")

/// Owns the app's one ``WorkBlockEngine``: every trigger reports here, and every
/// enforcer (the Chrome native host now, app blocking next) reads the merged policy.
@MainActor
@Observable
final class WorkBlockCoordinator {
    private(set) var profiles: [WorkBlockProfile]
    private(set) var engine: WorkBlockEngine
    @ObservationIgnored private let store: WorkBlockStore

    init(store: WorkBlockStore = WorkBlockStore()) {
        self.store = store
        self.profiles = store.loadProfiles()
        self.engine = store.loadEngine()
    }

    func currentPolicy(at date: Date) -> WorkBlockPolicy? {
        engine.policy(at: date)
    }

    /// Docket reports one session at a time. A snapshot starts or continues
    /// that session's block, `nil` ends it, and an unhealthy connection keeps
    /// the block enforced until Docket answers again.
    func observeDocket(_ snapshot: BrowserPolicySnapshot?, at date: Date) {
        guard let snapshot else {
            engine.markHealthy(.docket)
            engine.endAll(from: .docket, observedAt: date)
            persist()
            return
        }
        let key = snapshot.sessionID.uuidString
        for block in engine.blocks where block.source == .docket && block.key != key {
            engine.end(source: .docket, key: block.key, observedAt: date)
        }
        let profile = WorkBlockProfile.matching(title: snapshot.task.title, in: profiles)
        engine.submit(WorkBlockObservation(
            source: .docket,
            key: key,
            title: snapshot.task.title,
            start: engine.blocks.first { $0.source == .docket && $0.key == key }?.start ?? date,
            plannedEnd: nil,
            allowList: profile?.allowList ?? .init(),
            observedAt: date
        ))
        if snapshot.connectionIsHealthy {
            engine.markHealthy(.docket)
        } else {
            engine.markUnhealthy(.docket)
        }
        persist()
    }

    /// The snapshot the Chrome native host publishes: Docket's own scopes plus
    /// the sites saved in the running block's profile.
    func browserPolicy(
        from snapshot: BrowserPolicySnapshot?,
        at date: Date
    ) -> BrowserPolicySnapshot? {
        guard let snapshot else { return nil }
        guard let policy = engine.policy(at: date) else { return snapshot }
        return snapshot.addingScopes(policy.allowList.webScopes)
    }

    func saveProfile(_ profile: WorkBlockProfile) {
        var updated = profiles
        if profile.isDefault {
            updated = updated.map { existing in
                var copy = existing
                copy.isDefault = false
                return copy
            }
        }
        if let index = updated.firstIndex(where: { $0.id == profile.id }) {
            updated[index] = profile
        } else {
            updated.append(profile)
        }
        profiles = updated
        persistProfiles()
    }

    func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        persistProfiles()
    }

    private func persist() {
        do {
            try store.saveEngine(engine)
        } catch {
            workBlockLogger.error("The work block state could not be saved.")
        }
    }

    private func persistProfiles() {
        do {
            try store.saveProfiles(profiles)
        } catch {
            workBlockLogger.error("The work block profiles could not be saved.")
        }
    }
}
