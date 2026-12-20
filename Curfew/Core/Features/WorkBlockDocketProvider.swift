import CurfewKit
import Foundation

/// Translates Docket active-work snapshots into standard work-block provider
/// events so Docket uses the same contract as calendar, script, and agent triggers.
@MainActor
final class WorkBlockDocketProvider: WorkBlockProvider {
    let providerID = "docket"
    let displayName = "Docket"

    private let activeKeys: @MainActor () -> [String]
    private let apply: @MainActor (WorkBlockProviderEvent) -> Bool

    init(
        activeKeys: @escaping @MainActor () -> [String],
        apply: @escaping @MainActor (WorkBlockProviderEvent) -> Bool
    ) {
        self.activeKeys = activeKeys
        self.apply = apply
    }

    func startProviding() {}
    func stopProviding() {}

    func observe(_ snapshot: BrowserPolicySnapshot?, at date: Date) {
        for event in Self.events(for: snapshot, activeKeys: activeKeys(), at: date) {
            _ = apply(event)
        }
    }

    static func events(
        for snapshot: BrowserPolicySnapshot?,
        activeKeys: [String],
        at date: Date
    ) -> [WorkBlockProviderEvent] {
        guard let snapshot else {
            return activeKeys.map { key in
                WorkBlockProviderEvent(
                    kind: .ended, provider: "docket", observedAt: date, key: key
                )
            } + [
                WorkBlockProviderEvent(
                    kind: .health, provider: "docket", observedAt: date, healthy: true
                )
            ]
        }
        let key = snapshot.sessionID.uuidString
        var events = activeKeys.filter { $0 != key }.map { staleKey in
            WorkBlockProviderEvent(
                kind: .ended, provider: "docket", observedAt: date, key: staleKey
            )
        }
        let context = WorkBlockContext.docketTask(
            title: snapshot.task.title,
            description: snapshot.task.description
        )
        if activeKeys.contains(key) {
            events.append(WorkBlockProviderEvent(
                kind: .contextUpdated, provider: "docket", observedAt: date,
                key: key, context: context
            ))
        } else {
            events.append(WorkBlockProviderEvent(
                kind: .started, provider: "docket", observedAt: date,
                key: key, start: date, plannedEnd: nil, context: context
            ))
        }
        events.append(WorkBlockProviderEvent(
            kind: .health, provider: "docket", observedAt: date,
            healthy: snapshot.connectionIsHealthy
        ))
        return events
    }
}
