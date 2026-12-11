import CurfewKit
import Foundation

// MARK: - Protected delegated work

/// Lets an agent say "I am mid-task, do not shut this machine down yet."
///
/// This tool is deliberately *not* on the consent queue that
/// `curfew_request_extension` and `curfew_set_schedule` use, and the reason is
/// worth stating plainly. Those two weaken the curfew: they move when the user
/// gets locked out, so a human has to say yes. This one does not. It cannot
/// unlock the display, cannot move the lock time, and cannot extend the
/// window. All it does is postpone the *destructive* half of enforcement —
/// terminating apps and powering the Mac off — so unfinished background work
/// is not thrown away.
///
/// Queueing it for approval would also be useless in the case that matters
/// most. The daemon's shutdown fires precisely when the Curfew app has stopped
/// responding, which is exactly when nobody can approve a consent sheet.
///
/// Three things keep it honest: the user can refuse agent claims outright via
/// `ProtectedWorkPolicy.acceptsAgentClaims`, every claim expires on its own
/// within one lease, and the total postponement is bounded by
/// `ProtectedWorkPolicy.maximumDeferralMinutes` no matter how many claims
/// arrive or how often they renew.
let declareWorkTool = MCPTool(
    name: "curfew_declare_work",
    description: """
    Declares that background work is in flight so Curfew postpones \
    terminating applications and shutting the Mac down. Pass a short \
    `label` describing the work, an optional `minutes` lease, and an \
    optional `claim_id` to renew an earlier claim (renew before the lease \
    expires to renew the delay within the shutdown delay limit). Returns the claim id and its expiry. \
    This does NOT unlock the screen, change the schedule, or extend the \
    curfew — the total postponement is capped by the user's policy.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "label": [
                "type": "string",
                "description": "Short description of the work, shown to the user."
            ],
            "minutes": [
                "type": "integer",
                "description": "Requested lease in minutes. Clamped to the user's ceiling."
            ],
            "claim_id": [
                "type": "string",
                "description": "UUID of an existing claim to renew."
            ]
        ] as [String: Any],
        "required": ["label"]
    ] as [String: Any],
    call: { arguments in
        guard let label = (arguments["label"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !label.isEmpty
        else {
            throw MCPToolError.invalidArgument("label is required.")
        }

        let policy = loadSharedSettings().protectedWork
        guard policy.acceptsAgentClaims else {
            throw MCPToolError.policyRefused(
                "This Curfew is configured to refuse agent work claims. "
                    + "Ask the user to enable them in Settings, or use `curfew-ctl work claim`."
            )
        }

        var claimID: UUID?
        if let raw = arguments["claim_id"] as? String {
            guard let parsed = UUID(uuidString: raw) else {
                throw MCPToolError.invalidArgument("claim_id must be a UUID.")
            }
            claimID = parsed
        }

        let requested = (arguments["minutes"] as? Int)
            ?? (arguments["minutes"] as? NSNumber)?.intValue

        do {
            let claim = try ProtectedWorkStore().claim(
                id: claimID,
                label: label,
                source: .mcp,
                leaseMinutes: requested,
                now: Date(),
                policy: policy
            )
            let note = "Renew before expiry to keep delaying shutdown within the configured limit. "
                + "This does not unlock the screen or change the schedule."
            let payload: [String: Any] = [
                "claim_id": claim.id.uuidString,
                "label": claim.label,
                "expires_at": ISO8601DateFormatter().string(from: claim.expiresAt),
                "max_deferral_minutes": policy.maximumDeferralMinutes,
                "note": note
            ]
            return [jsonContent(payload)]
        } catch {
            throw MCPToolError.queueUnavailable(
                "Could not record the work claim: \(error.localizedDescription)"
            )
        }
    }
)

/// Drops a claim early. Optional — a claim expires on its own — but releasing
/// promptly means enforcement resumes the moment the work is actually done.
let releaseWorkTool = MCPTool(
    name: "curfew_release_work",
    description: """
    Releases a protected-work claim filed by `curfew_declare_work`, letting \
    Curfew resume application termination and shutdown when no other claim or detected work delays them. \
    It does not unlock the screen. Pass the `claim_id` you were given.
    """,
    inputSchema: [
        "type": "object",
        "properties": [
            "claim_id": [
                "type": "string",
                "description": "UUID returned by curfew_declare_work."
            ]
        ] as [String: Any],
        "required": ["claim_id"]
    ] as [String: Any],
    call: { arguments in
        guard let raw = arguments["claim_id"] as? String,
              let id = UUID(uuidString: raw)
        else {
            throw MCPToolError.invalidArgument("claim_id must be a UUID.")
        }
        do {
            try ProtectedWorkStore().release(id: id)
        } catch {
            throw MCPToolError.queueUnavailable(
                "Could not release the work claim: \(error.localizedDescription)"
            )
        }
        return [textContent("Released claim \(id.uuidString).")]
    }
)
