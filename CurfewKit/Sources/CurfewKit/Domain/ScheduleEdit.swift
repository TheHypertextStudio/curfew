import Foundation

/// The single rule for turning a schedule edit into saved settings, shared by
/// the Settings editor, MCP requests, and `curfew-ctl schedule set`.
///
/// Every edit starts from the pending schedule when one exists, so edits made
/// one day at a time accumulate instead of replacing each other. The result is
/// still classified against the live schedule, so stacking cannot shorten the
/// cooldown for any loosening it contains.
public enum ScheduleEdit {
    /// The schedule an edit should start from.
    public static func base(of settings: CurfewSettings) -> WeeklySchedule {
        settings.pendingScheduleChange?.proposedSchedule ?? settings.schedule
    }

    /// Applies `edit` to ``base(of:)`` and returns the settings to persist.
    public static func propose(
        on settings: CurfewSettings,
        automaticScheduleEnabled: Bool,
        policy: SchedulePolicyEngine,
        now: Date,
        edit: (inout WeeklySchedule) -> Void
    ) -> CurfewSettings {
        var proposed = base(of: settings)
        edit(&proposed)
        return replacing(
            settings, with: proposed, automaticScheduleEnabled: automaticScheduleEnabled,
            policy: policy, now: now
        )
    }

    /// Returns the settings to persist when `proposed` replaces whatever
    /// schedule is live or pending.
    public static func replacing(
        _ settings: CurfewSettings,
        with proposed: WeeklySchedule,
        automaticScheduleEnabled: Bool,
        policy: SchedulePolicyEngine,
        now: Date
    ) -> CurfewSettings {
        var next = settings
        guard settings.hasCompletedInitialSetup, automaticScheduleEnabled else {
            next.schedule = proposed
            next.pendingScheduleChange = nil
            return next
        }
        let classification = policy.classifyChange(from: settings.schedule, to: proposed)
        guard classification != .noChange else {
            next.pendingScheduleChange = nil
            return next
        }
        next.pendingScheduleChange = keptCooldown(
            settings.pendingScheduleChange, proposed: proposed,
            classification: classification, policy: policy
        ) ?? PendingScheduleChange(
            proposedSchedule: proposed,
            requestedAt: now,
            effectiveAt: policy.earliestEffectiveDate(for: classification, requestedAt: now),
            classification: classification
        )
        return next
    }

    /// A pending loosening has already been waiting since it was requested.
    /// An edit that only tightens that pending schedule adds no new loosening,
    /// so restarting its 24-hour wait would punish tightening.
    private static func keptCooldown(
        _ pending: PendingScheduleChange?,
        proposed: WeeklySchedule,
        classification: ScheduleChangeClassification,
        policy: SchedulePolicyEngine
    ) -> PendingScheduleChange? {
        guard let pending, pending.classification == .weaker, classification == .weaker,
              policy.classifyChange(from: pending.proposedSchedule, to: proposed) != .weaker
        else { return nil }
        var kept = pending
        kept.proposedSchedule = proposed
        return kept
    }
}
