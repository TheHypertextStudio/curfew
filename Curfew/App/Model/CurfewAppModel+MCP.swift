import CurfewKit
import Foundation
import OSLog

/// MCP consent handling — routing new requests through the AI consent
/// policy, applying an approved request's effect, and persisting the
/// approve/deny decision back to the queue file. Split out of `+Actions`
/// so this self-contained concern doesn't crowd the general action list.
@MainActor
extension CurfewAppModel {
    // MARK: - MCP consent

    /// Requests older than this window are from a prior session and are
    /// denied automatically rather than surfacing stale consent sheets.
    private static let mcpRequestMaxAge: TimeInterval = 3600

    /// Builds the consent sheet presentation for `request` from current model
    /// state so the UI and policy checks share one availability rule.
    func consentPresentation(for request: MCPPendingRequest) -> ConsentPresentation {
        ConsentPresentation(
            request: request,
            schedule: settings.schedule,
            extensionMinutes: settings.extensionDurationMinutes,
            canRequestExtension: state.canRequestExtension,
            extensionsRemaining: extensionsRemaining,
            pendingScheduleChange: settings.pendingScheduleChange
        )
    }

    /// Invoked by `MCPRequestMonitor` when new pending requests arrive.
    /// Applies auto-approve or auto-deny based on `aiConsentPolicy`; queues
    /// the rest in `pendingMCPRequests` for the consent sheet.
    ///
    /// Override requests are always denied regardless of policy — the
    /// friction model (cooldown + reason + hold) is the structural defence
    /// against impulsive overrides and applies only in-app. The MCP tool
    /// surface no longer advertises `request_override`; this guard catches
    /// legacy entries left in the queue file from older builds.
    ///
    /// Unsigned or signature-invalid requests are routed to the consent
    /// sheet even under `.autoApprove`, closing the bypass surface where a
    /// rogue user-process could append a forged request and have the app
    /// approve it silently.
    func handleNewMCPRequests(_ requests: [MCPPendingRequest]) {
        guard !privilegedHelperManager.maintenancePaused else { return }
        for request in requests {
            if recoverMCPScheduleIfNeeded(request) || recoverMCPGrantIfNeeded(request) {
                continue
            }
            recordAuditMCPRequestReceived(request)
            if request.tool == .requestOverride {
                denyMCPRequestByPolicy(
                    request,
                    reason: "Override grants are user-only — confirm one in-app."
                )
                continue
            }
            let policy = effectiveConsentPolicy(for: request)
            if policy == .deny {
                denyMCPRequestByPolicy(request, reason: "Consent policy set to deny all.")
                continue
            }
            if let unavailableReason = mcpUnavailabilityReason(for: request, at: currentTime) {
                denyMCPRequestByPolicy(request, reason: unavailableReason)
                continue
            }
            switch policy {
            case .autoApprove:
                autoApproveMCPRequest(request)
            case .deny:
                break
            case .queue:
                enqueueMCPRequest(request)
            }
        }
    }

    private func enqueueMCPRequest(_ request: MCPPendingRequest) {
        guard !pendingMCPRequests.contains(where: { $0.id == request.id }) else { return }
        pendingMCPRequests.append(request)
        recordAuditMCPDecision(.mcpRequestQueued, request: request, actor: .app)
        guard !isDemoSession else { return }
        appRouter.activate()
        appRouter.openWindow(id: MainWorkspaceSection.windowID)
    }

    /// Denies any queued MCP requests that have expired or are no longer
    /// approvable so the consent sheet never presents a disabled Approve button.
    func pruneUnavailableMCPRequests() {
        guard !pendingMCPRequests.isEmpty else { return }
        for request in pendingMCPRequests {
            if let reason = mcpUnavailabilityReason(for: request, at: currentTime) {
                denyMCPRequestByPolicy(request, reason: reason)
            }
        }
    }

    private func mcpUnavailabilityReason(
        for request: MCPPendingRequest,
        at now: Date
    ) -> String? {
        if now.timeIntervalSince(request.requestedAt) > Self.mcpRequestMaxAge {
            return "Request expired."
        }
        let presentation = consentPresentation(for: request)
        return presentation.canApprove ? nil : presentation.detail
    }

    /// Returns the effective policy for `request` after applying signature
    /// verification: a missing or invalid signature downgrades
    /// `.autoApprove` to `.queue` so the consent sheet always shows for
    /// requests we can't authenticate. Signed-and-valid requests honor
    /// the user's configured policy unchanged.
    private func effectiveConsentPolicy(for request: MCPPendingRequest) -> AIConsentPolicy {
        guard aiConsentPolicy == .autoApprove else {
            return aiConsentPolicy
        }
        return MCPRequestSigner.verify(request) ? .autoApprove : .queue
    }

    /// Confirms that a matching outcome reached disk. An extension's runtime receipt
    /// survives a failed acknowledgement so recovery never grants the request again.
    @discardableResult
    func writeMCPQueueUpdate(_ request: MCPPendingRequest) -> Bool {
        guard !isDemoSession else { return false }
        do {
            return try mcpRequestQueueStore.acknowledge(request)
        } catch {
            let logger = Logger(subsystem: "studio.hypertext.curfew", category: "mcp-queue")
            let requestID = request.id
            let reason = error.localizedDescription
            logger.error(
                "failed to persist MCP decision for \(requestID, privacy: .public): \(reason, privacy: .public)"
            )
            return false
        }
    }

    // MARK: - Private MCP helpers

    /// Applies `request`'s effect and reports whether it actually took hold,
    /// so ``approveMCPRequest(_:)`` can record the true outcome rather than
    /// unconditionally claiming success.
    func applyMCPAction(_ request: MCPPendingRequest) -> Bool {
        switch request.tool {
        case .requestExtension:
            // Grant an extension if the budget allows and we're in warning phase.
            guard state.canRequestExtension else { return false }
            guard grantPersistentExtension(request: request) else {
                extensionsRemaining = extensionTracker.remaining
                if runtimePersistenceError == nil {
                    recordAuditExtensionDenied(
                        reason: "budget_exhausted", actor: Self.auditActor(for: request)
                    )
                }
                return false
            }
            extensionsRemaining = extensionTracker.remaining
            activityRecorder.recordExtensionGranted(
                minutes: settings.extensionDurationMinutes,
                at: currentTime
            )
            runtimeState.journalRevision += 1
            recordAuditExtensionGranted(
                minutes: settings.extensionDurationMinutes, actor: Self.auditActor(for: request)
            )
            refreshAfterUserAction()
            return true
        case .requestOverride:
            // Override grants are user-only. The friction model — 5-minute
            // cooldown, 50-character reason, 3-second hold — is the
            // structural defense against impulsive overrides; routing any
            // of that through a remote channel undermines the contract.
            // Legacy queue entries that still reach this case are denied
            // upstream in `handleNewMCPRequests`; this branch is a guard
            // against a queue file racing in mid-removal.
            return false
        case .setSchedule:
            return applyMCPScheduleUpdate(request)
        }
    }

    /// Parses a queued `.setSchedule` request and routes it through the same
    /// `queueScheduleUpdate` path the in-app editor uses, so `SchedulePolicyEngine`
    /// applies anti-bypass classification (strictly better = next day;
    /// weaker = 24 h cooldown). Malformed payloads no-op rather than throw —
    /// the tool-side validator already rejected the common failures before
    /// the request was queued.
    private func applyMCPScheduleUpdate(_ request: MCPPendingRequest) -> Bool {
        guard
            let data = request.argumentsJSON.data(using: .utf8),
            let args = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let weekdayName = args["weekday"] as? String,
            let weekday = mcpWeekday(from: weekdayName),
            let lockTime = args["lock_time"] as? String,
            let lockMinutes = parseHHMMMinutes(lockTime)
        else {
            return false
        }

        adoptExternalScheduleIfNeeded()
        let base = ScheduleEdit.base(of: settings)
        let currentRule = base.rule(for: weekday)
        let unlockMinutes: Int? = if let unlockString = args["unlock_time"] as? String {
            parseHHMMMinutes(unlockString)
        } else {
            nil
        }
        let isDayOff: Bool? = if let flag = args["is_day_off"] as? Bool {
            flag
        } else if let flagString = args["is_day_off"] as? String {
            (flagString as NSString).boolValue
        } else {
            nil
        }

        var proposedRules = base.rules
        proposedRules[weekday] = currentRule.applyingClockUpdate(
            lockMinutes: lockMinutes,
            unlockMinutes: unlockMinutes,
            isDayOff: isDayOff
        )
        let proposed = WeeklySchedule(rules: proposedRules)
        return queueScheduleUpdate(
            proposed,
            requestedBy: Self.auditActor(for: request),
            request: request
        )
    }

    /// Local version of the `weekdayFromName` helper that lives in the MCP
    /// tool file — the app target doesn't depend on the MCP server binary,
    /// so we keep a second copy here to avoid pulling the CLI target into
    /// the app module graph.
    private func mcpWeekday(from name: String) -> Weekday? {
        switch name.lowercased() {
        case "monday": .monday
        case "tuesday": .tuesday
        case "wednesday": .wednesday
        case "thursday": .thursday
        case "friday": .friday
        case "saturday": .saturday
        case "sunday": .sunday
        default: nil
        }
    }

    /// Parses "HH:MM" (24 h) to minutes-past-midnight.
    private func parseHHMMMinutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              hour >= 0, hour < 24, minute >= 0, minute < 60
        else {
            return nil
        }
        return hour * 60 + minute
    }
}
