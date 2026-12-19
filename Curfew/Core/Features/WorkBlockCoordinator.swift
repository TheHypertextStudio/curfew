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
    private(set) var settings: WorkBlockSettings
    @ObservationIgnored private let store: WorkBlockStore
    /// One ID for the whole run of blocks, so Chrome keeps a blocked page's
    /// request while the same blocks run and drops it once they end.
    @ObservationIgnored private var browserSessionID: UUID?

    static let breakLength: TimeInterval = 15 * 60
    /// A reason shorter than this is a reflex, not a reason.
    static let minimumReasonLength = 10

    init(store: WorkBlockStore = WorkBlockStore()) {
        self.store = store
        self.profiles = store.loadProfiles()
        self.engine = store.loadEngine()
        self.settings = store.loadSettings()
    }

    var passwordManagerBundleID: String? {
        settings.passwordManagerBundleID
    }

    func setPasswordManager(_ bundleID: String?) {
        settings.passwordManagerBundleID = bundleID
        saveSettings()
    }

    private func saveSettings() {
        do {
            try store.saveSettings(settings)
        } catch {
            workBlockLogger.error("The work block settings could not be saved.")
        }
    }

    /// The one calendar whose timed events start work blocks, if chosen.
    var calendarID: String? {
        settings.calendarID
    }

    func setCalendar(_ calendarID: String?) {
        settings.calendarID = calendarID
        saveSettings()
    }

    /// Each running event starts or extends its block. An event that moved
    /// earlier or vanished sends nothing, so its block keeps the promised end.
    func observeCalendar(_ events: [WorkBlockCalendarEvent], at date: Date) {
        for event in events {
            let profile = WorkBlockProfile.matching(title: event.title, in: profiles)
            engine.submit(WorkBlockObservation(
                source: .calendar,
                key: event.id,
                title: event.title,
                start: event.start,
                plannedEnd: event.end,
                allowList: profile?.allowList ?? .init(),
                context: .calendarEvent(title: event.title, notes: event.notes, url: event.url),
                observedAt: date
            ))
        }
        engine.markHealthy(.calendar)
        persist()
    }

    /// Starts a block by hand that ends after `minutes` and cannot be ended sooner.
    func startManualBlock(profile: WorkBlockProfile, minutes: Int, at date: Date) {
        engine.submit(WorkBlockObservation(
            source: .manual,
            key: UUID().uuidString,
            title: profile.name,
            start: date,
            plannedEnd: date.addingTimeInterval(TimeInterval(minutes) * 60),
            allowList: profile.allowList,
            observedAt: date
        ))
        persist()
    }

    /// Starts or extends a block for a script, an assistant or the loopback
    /// endpoint. None of them can end or shorten one.
    func start(_ request: WorkBlockStartRequest, at date: Date) -> WorkBlockInbox.Outcome {
        do {
            let result = try engine.start(request, profiles: profiles, at: date)
            persist()
            return .success(result)
        } catch let error as WorkBlockStartError {
            return .failure(error)
        } catch {
            return .failure(.malformedRequest)
        }
    }

    /// Applies one event from a script, agent or local app. A started block
    /// also gets the profile whose name matches its title.
    @discardableResult
    func applyProviderEvent(_ event: WorkBlockProviderEvent) -> Bool {
        let profile = event.context.flatMap {
            WorkBlockProfile.matching(title: $0.title, in: profiles)
        }
        let applied = engine.apply(event, allowList: profile?.allowList ?? .init())
        if applied { persist() }
        return applied
    }

    /// Ends every block that started before a break-glass release. The engine
    /// remembers the release, so honoring the same one again changes nothing.
    func honorBreakGlass(_ release: BreakGlassRelease?) {
        guard let release, currentPolicy(at: release.issuedAt) != nil else { return }
        engine.honorBreakGlass(issuedAt: release.issuedAt)
        persist()
        workBlockLogger.notice("break-glass ended the running work blocks")
    }

    /// Answers every request `curfew-ctl` and `curfew-mcp` have queued.
    func drain(_ inbox: WorkBlockInbox, at date: Date) {
        for request in inbox.pending() {
            inbox.complete(request.id, with: start(request, at: date))
        }
    }

    /// Lets one more app through for the rest of the running blocks. The
    /// typed reason gates the action but is never stored.
    @discardableResult
    func allowApplication(_ bundleID: String, reason: String, at date: Date) -> Bool {
        guard reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= Self
            .minimumReasonLength,
            engine.policy(at: date) != nil
        else { return false }
        engine.allowApplicationForRunningBlocks(bundleID, at: date)
        persist()
        return true
    }

    /// Lets one website through for the rest of the running blocks, by the
    /// same rule as ``allowApplication(_:reason:at:)``. It returns the scope
    /// Chrome now allows, or `nil` when the reason or the block is missing.
    func allowWebsite(
        _ destination: NormalizedHTTPDestination,
        reason: String,
        at date: Date
    ) -> BrowserDestinationScope? {
        guard reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= Self
            .minimumReasonLength,
            engine.policy(at: date) != nil,
            let scope = try? BrowserDestinationScope.validatedOrigin(destination.origin)
        else { return nil }
        engine.allowWebsiteForRunningBlocks(scope, at: date)
        persist()
        return scope
    }

    /// Opens a site the judge decided belongs to the work, for the rest of
    /// every running block, as a typed reason would.
    func allowJudgedWebsite(_ scope: BrowserDestinationScope, at date: Date) -> Bool {
        guard engine.policy(at: date) != nil else { return false }
        engine.allowWebsiteForRunningBlocks(scope, at: date)
        persist()
        return true
    }

    /// Whether Chrome's request names the session these work blocks gave it,
    /// rather than a Docket task's.
    func ownsBrowserSession(_ sessionID: UUID?) -> Bool {
        sessionID != nil && sessionID == browserSessionID
    }

    func canRequestBreak(at date: Date) -> Bool {
        engine.canTakeBreak(at: date)
    }

    @discardableResult
    func requestBreak(at date: Date) -> Bool {
        guard engine.takeBreak(for: Self.breakLength, at: date) else { return false }
        persist()
        return true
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
            context: .docketTask(
                title: snapshot.task.title,
                description: snapshot.task.description
            ),
            observedAt: date
        ))
        if snapshot.connectionIsHealthy {
            engine.markHealthy(.docket)
        } else {
            engine.markUnhealthy(.docket)
        }
        persist()
    }

    /// The snapshot the Chrome native host publishes. A Docket task keeps its
    /// own scopes and review, plus the sites saved in the running block's
    /// profile. A block started any other way limits Chrome on its own, so
    /// website limits never depend on Docket.
    func browserPolicy(
        from snapshot: BrowserPolicySnapshot?,
        at date: Date
    ) -> BrowserPolicySnapshot? {
        guard let policy = engine.policy(at: date) else {
            browserSessionID = nil
            return snapshot
        }
        if let snapshot {
            return snapshot.addingScopes(policy.allowList.webScopes)
        }
        let sessionID = browserSessionID ?? UUID()
        browserSessionID = sessionID
        return .forWorkBlock(
            sessionID: sessionID,
            context: BrowserWorkBlockContext(
                title: policy.blocks.first?.title ?? "Work block",
                endsAt: policy.plannedEnd,
                startedAt: policy.blocks.map(\.start).min(),
                canTakeBreak: engine.canTakeBreak(at: date)
            ),
            scopes: policy.allowList.webScopes,
            breakEndsAt: engine.breakEnd(at: date),
            generatedAt: date
        )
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
