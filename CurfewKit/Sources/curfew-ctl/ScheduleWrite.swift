import CurfewKit
import Foundation

/// The confirm-and-save path every schedule command shares. The journal
/// write is what the running app adopts; the external-preferences stamp is
/// touched too so every terminal write reaches the app the same way.
enum ScheduleWrite {
    struct State {
        let settings: CurfewSettings
        let automaticScheduleEnabled: Bool
    }

    struct Outcome {
        let before: CurfewSettings
        let after: CurfewSettings
        let dryRun: Bool
        var saved = false

        var changed: Bool {
            before != after
        }

        /// What `schedule show` reports once the command finishes, or would
        /// report after a dry run.
        var result: CurfewSettings {
            saved || dryRun ? after : before
        }
    }

    static func load(from store: CurfewSettingsStore) throws -> State {
        let settings = try store.loadChecked()
        guard settings.hasCompletedInitialSetup else {
            throw CLIError(
                "state.unavailable", "Open Curfew and complete setup before editing the schedule.",
                exitStatus: 69
            )
        }
        return State(
            settings: settings,
            automaticScheduleEnabled: AutomaticScheduleConsentPolicy.isEnabled(
                savedConsent: store.loadAutomaticScheduleConsent(),
                hasCompletedInitialSetup: true, flavor: .current
            )
        )
    }

    /// Saves `proposal.after` once the person confirms, unless nothing
    /// changes or the caller asked for a dry run.
    static func save(
        _ proposal: Outcome, store: CurfewSettingsStore,
        coordinator: ExternalPreferencesCoordinator, now: Date,
        confirm: (String) throws -> Bool
    ) throws -> Outcome {
        guard proposal.changed, !proposal.dryRun,
              try confirm(summary(from: proposal.before, to: proposal.after)) else {
            return proposal
        }
        try commit(proposal.after, replacing: proposal.before, store: store, now: now)
        try coordinator.markChanged()
        var outcome = proposal
        outcome.saved = true
        return outcome
    }

    private static func commit(
        _ next: CurfewSettings, replacing settings: CurfewSettings,
        store: CurfewSettingsStore, now: Date
    ) throws {
        do {
            try store.commitSchedule(next, replacing: settings, request: nil, at: now)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            throw CLIError(
                "state.unavailable", "Open Curfew once before editing the schedule.",
                exitStatus: 69
            )
        } catch let error as CocoaError where error.code == .fileWriteUnknown {
            throw CLIError(
                "state.changed", "The schedule changed while this command ran.",
                action: "Run the command again to edit the latest schedule.", exitStatus: 75
            )
        }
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
        try CLIText.print(message, title: "Schedule", options: options)
    }

    /// The schedule a `--json` caller would see from `schedule show` after
    /// this command, plus whether anything changed and was saved.
    static func jsonObject(_ outcome: Outcome) throws -> [String: Any] {
        var object = try JSONSerialization.jsonObject(with: ScheduleCommand.jsonData(
            settings: outcome.result, automaticScheduleEnabled: true
        )) as? [String: Any] ?? [:]
        for key in ["schema_version", "status", "automatic_schedule_enabled"] {
            object.removeValue(forKey: key)
        }
        object["changed"] = outcome.changed
        object["saved"] = outcome.saved
        object["dry_run"] = outcome.dryRun
        return object
    }

    static func summary(from settings: CurfewSettings, to next: CurfewSettings) -> String {
        let before = ScheduleEdit.base(of: settings)
        let after = ScheduleEdit.base(of: next)
        let lines = zip(Weekday.allCases, after.reviewLines).filter { day, _ in
            before.rule(for: day) != after.rule(for: day)
        }.map { "  \($0.1)" }
        let when = if let pending = next.pendingScheduleChange {
            "Takes effect \(pending.effectiveAt.formatted(date: .abbreviated, time: .shortened))" +
                (pending.classification == .weaker ? " after the 24-hour wait." : ".")
        } else {
            "Takes effect now."
        }
        return (lines.isEmpty ? ["  The pending change is cancelled."] : lines)
            .joined(separator: "\n") + "\n" + when
    }
}
