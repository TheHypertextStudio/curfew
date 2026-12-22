import CurfewKit
import Foundation

// MARK: - Status tools

let statusTool = MCPTool.makeStatus()

extension MCPTool {
    static func makeStatus(store: CurfewObservedStatusStore = CurfewObservedStatusStore())
        -> MCPTool {
        MCPTool(
            name: "curfew_status",
            description: """
            Returns Curfew's latest app-observed enforcement phase, remaining \
            time, and extension availability. If the app is off or its last \
            observation is stale, phase is unknown instead of a schedule guess.
            """,
            inputSchema: emptySchema(),
            call: { _ in
                let settings = loadSharedSettings()
                let now = Date()
                let status = store.loadFresh(at: now)

                var lines = ["Phase: \(status?.phase ?? "unknown")"]
                lines.append(contentsOf: statusPhaseLines(status))
                let canExtend = status?.canRequestExtension == true ? "yes" : "no"
                lines.append("Can request extension: \(canExtend)")
                lines.append(contentsOf: protectedWorkLines(settings: settings, now: now))
                return [textContent(lines.joined(separator: "\n"))]
            }
        )
    }
}

/// The phase-specific lines of `curfew_status`.
private func statusPhaseLines(_ status: CurfewObservedStatus?) -> [String] {
    var lines: [String] = []
    switch status?.phase {
    case "locked":
        if let unlock = status?.unlockDate {
            lines.append("Unlocks: \(formatTime(unlock))")
        }
    case "day_off":
        lines.append("No curfew today.")
    case "unknown", nil:
        lines.append(status?.availabilityDescription ?? "No recent Curfew status is available.")
    default:
        if let minutes = status?.minutesRemaining {
            lines.append("Minutes remaining: \(minutes)")
        }
        if let lock = status?.lockDate {
            lines.append("Locks at: \(formatTime(lock))")
        }
        if let stage = status?.warningStage, stage != "none" {
            lines.append("Warning stage: \(stage)")
        }
    }
    return lines
}

/// Surfaced in `curfew_status` so an agent can tell whether its own claim is
/// still live without filing another one to find out.
private func protectedWorkLines(settings: CurfewSettings, now: Date) -> [String] {
    let claims = ProtectedWorkStore().activeClaims(now: now)
    guard !claims.isEmpty else {
        return ["Protected work: none"]
    }
    var lines = ["Protected work: \(claims.count) active claim(s)"]
    for claim in claims {
        let remaining = max(0, Int(claim.expiresAt.timeIntervalSince(now)) / 60)
        lines.append("  \(claim.label) — \(remaining) min left (\(claim.source.rawValue))")
    }
    lines.append("Max deferral: \(settings.protectedWork.maximumDeferralMinutes) min")
    return lines
}

let scheduleTool = MCPTool.makeSchedule()

extension MCPTool {
    static func makeSchedule(
        settingsStore: CurfewSettingsStore? = nil,
        flavor: CurfewFlavor = .current
    ) -> MCPTool {
        let store = settingsStore ?? CurfewSettingsStore.production()
        return MCPTool(
            name: "curfew_schedule",
            description: """
            Returns the saved weekly Curfew schedule, whether automatic weekly \
            lockouts are active, and any pending anti-bypass change.
            """,
            inputSchema: emptySchema(),
            call: { _ in
                let settings = try store.loadChecked()
                let enabled = AutomaticScheduleConsentPolicy.isEnabled(
                    savedConsent: store.loadAutomaticScheduleConsent(),
                    hasCompletedInitialSetup: settings.hasCompletedInitialSetup,
                    flavor: flavor
                )
                var lines = [
                    "Automatic weekly schedule: \(enabled ? "on" : "off")",
                    "Saved weekly schedule:"
                ]
                if !enabled {
                    lines
                        .append(
                            "  These saved rules are inactive; authorized remote locks remain available."
                        )
                }
                lines.append(contentsOf: settings.schedule.reviewLines.map { "  \($0)" })
                if let pending = settings.pendingScheduleChange {
                    let fmt = DateFormatter()
                    fmt.dateStyle = .medium
                    fmt.timeStyle = .none
                    lines
                        .append(
                            "Pending change effective: \(fmt.string(from: pending.effectiveAt))"
                        )
                }
                return [textContent(lines.joined(separator: "\n"))]
            }
        )
    }
}

let budgetTool = MCPTool.makeBudget()

extension MCPTool {
    static func makeBudget(
        loadSettings: @escaping () -> CurfewSettings = loadSharedSettings,
        openStore: @escaping () -> ActivityStore? = openSharedActivityStore,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) -> MCPTool {
        MCPTool(
            name: "curfew_budget",
            description: """
            Returns this week's extension and override budget: weekly limits, how many \
            have been used so far, remaining slots, and duration per slot. Useful for \
            deciding whether to request an extension or escalate to an override.
            """,
            inputSchema: emptySchema(),
            call: { _ in
                let settings = loadSettings()
                let now = now()
                let weekStart = calendar
                    .startOfMostRecent(settings.resetWeekday, onOrBefore: now)
                    ?? calendar.startOfWeek(for: now)
                let events = (try? openStore()?.events(in: weekStart ... now)) ?? []

                let extsUsed = events.count(where: { $0.kind == .extensionGranted })
                let ovsUsed = events.count(where: { $0.kind == .overrideGranted })
                let extsRemaining = max(0, settings.extensionWeeklyLimit - extsUsed)
                let ovsRemaining = max(0, settings.overrideWeeklyLimit - ovsUsed)

                let lines: [String] = [
                    "Extensions: \(extsRemaining)/\(settings.extensionWeeklyLimit) remaining " +
                        "(\(settings.extensionDurationMinutes) min each)",
                    "Overrides:  \(ovsRemaining)/\(settings.overrideWeeklyLimit) remaining " +
                        "(\(settings.overrideDurationMinutes) min each)",
                    "Resets:     \(settings.resetWeekday.shortName)"
                ]
                return [textContent(lines.joined(separator: "\n"))]
            }
        )
    }
}

/// Compact structured equivalent of `curfew_status` for clients that want
/// just the clock. Returns `{ minutes, mode, trigger }` so an AI assistant
/// can answer "how much time is left" without parsing prose.
///
/// `mode` is currently `"time"`; trigger is taken from the observation or
/// `"unknown"` when the app has not reported recently.
let timeRemainingTool = MCPTool.makeTimeRemaining()

extension MCPTool {
    static func makeTimeRemaining(store: CurfewObservedStatusStore = CurfewObservedStatusStore())
        -> MCPTool {
        MCPTool(
            name: "curfew_get_time_remaining",
            description: """
            Returns a compact app-observed countdown. Minutes are absent and \
            phase is unknown when Curfew is off or its observation is stale.
            """,
            inputSchema: emptySchema(),
            call: { _ in
                let now = Date()
                let status = store.loadFresh(at: now)

                var payload: [String: Any] = [
                    "phase": status?.phase ?? "unknown",
                    "mode": status?.mode ?? "unknown",
                    "trigger": status?.trigger ?? "unknown"
                ]
                if let minutes = status?.minutesRemaining {
                    payload["minutes"] = minutes
                }
                return [jsonContent(payload)]
            }
        )
    }
}

/// Formats `date` as a locale-sensitive short time string, e.g. `"6:00 PM"`.
private func formatTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.timeStyle = .short
    formatter.dateStyle = .none
    return formatter.string(from: date)
}
