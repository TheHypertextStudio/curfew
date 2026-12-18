import CurfewKit
import Foundation

/// The confirm-and-save path for weekly limit commands. Every value goes
/// through ``WeeklyLimitPolicy``, the rule the Settings window uses.
enum LimitsWrite {
    struct Outcome {
        let before: CurfewSettings
        let after: CurfewSettings
        let dryRun: Bool
        var saved = false

        var changed: Bool {
            before != after
        }

        var result: CurfewSettings {
            saved || dryRun ? after : before
        }
    }

    static func load(from store: CurfewSettingsStore) throws -> CurfewSettings {
        let settings = try store.loadChecked()
        guard settings.hasCompletedInitialSetup else {
            throw CLIError(
                "state.unavailable", "Open Curfew and complete setup before changing limits.",
                exitStatus: 69
            )
        }
        return settings
    }

    /// Whether the running app last reported a lockout.
    static func observedLock(at now: Date) -> Bool {
        CurfewObservedStatusStore().loadFresh(at: now)?.phase == phaseName(.locked)
    }

    /// A locked app adopts lower limits but ignores waiting raises until it
    /// unlocks, so a raise or a withdrawal saved now would be lost. Refusing
    /// it keeps the terminal from reporting a change the app never makes.
    static func save(
        _ proposal: Outcome, locked: Bool, store: CurfewSettingsStore,
        coordinator: ExternalPreferencesCoordinator, confirm: (String) throws -> Bool
    ) throws -> Outcome {
        if locked, proposal.after.pendingLimitChanges != proposal.before.pendingLimitChanges {
            throw CLIError(
                "state.unavailable",
                "This Mac is locked, so a raise cannot be saved or withdrawn now.",
                action: "Run the command again after Curfew unlocks. Lower limits apply now.",
                exitStatus: 69
            )
        }
        guard proposal.changed, !proposal.dryRun,
              try confirm(summary(from: proposal.before, to: proposal.after)) else {
            return proposal
        }
        store.save(proposal.after)
        try coordinator.markChanged()
        var outcome = proposal
        outcome.saved = true
        return outcome
    }

    static func summary(from settings: CurfewSettings, to next: CurfewSettings) -> String {
        WeeklyLimit.allCases.compactMap { limit -> String? in
            let before = settings.pendingLimitChange(for: limit)
            let after = next.pendingLimitChange(for: limit)
            let value = limit.text(next[limit])
            if let after, after != before {
                let when = after.effectiveAt.formatted(date: .abbreviated, time: .shortened)
                return "  \(limit.title): \(limit.text(after.value)) from \(when), " +
                    "after the 24-hour wait. Until then it stays \(value)."
            }
            if settings[limit] != next[limit] {
                return "  \(limit.title): \(value) now."
            }
            if let before, after == nil {
                return "  \(limit.title): stays \(value). The raise to " +
                    "\(limit.text(before.value)) is withdrawn."
            }
            return nil
        }.joined(separator: "\n")
    }

    static func report(_ outcome: Outcome, unchanged: String, options: CLIOptions) throws {
        if options.json {
            try CLIOutput.printJSON(jsonObject(outcome))
            return
        }
        let summary = summary(from: outcome.before, to: outcome.after)
        let message = if !outcome.changed {
            unchanged
        } else if outcome.saved {
            "Saved.\n" + summary
        } else if outcome.dryRun {
            "Dry run. Nothing was saved.\n" + summary
        } else {
            "Nothing was saved."
        }
        try CLIText.print(message, title: "Weekly limits", options: options)
    }

    static func jsonObject(_ outcome: Outcome) throws -> [String: Any] {
        let result = outcome.result
        return try [
            "extensions": [
                "weekly_limit": result.extensionWeeklyLimit,
                "duration_seconds": CLIOutput.durationSeconds(result.extensionDurationMinutes)
            ],
            "overrides": [
                "weekly_limit": result.overrideWeeklyLimit,
                "duration_seconds": CLIOutput.durationSeconds(result.overrideDurationMinutes)
            ],
            "pending_changes": LimitsShowCommand.pendingJSON(result),
            "changed": outcome.changed,
            "saved": outcome.saved,
            "dry_run": outcome.dryRun
        ]
    }
}
