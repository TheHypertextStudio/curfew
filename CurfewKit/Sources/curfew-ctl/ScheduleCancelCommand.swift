import ArgumentParser
import CurfewKit
import Foundation

/// Withdraws the waiting schedule change. The schedule in force never gets
/// looser, so the cancel applies at once, as setting the days back does in
/// Curfew Settings.
struct ScheduleCancelCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "cancel",
        abstract: "Withdraw the waiting schedule change and keep the rules in force."
    )

    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(name: [.long, .customShort("y")], help: "Save without asking for confirmation.")
    var yes = false
    @OptionGroup var options: CLIOptions

    func run() throws {
        let outcome = try perform(
            store: .production(), coordinator: ExternalPreferencesCoordinator(), now: Date()
        ) { summary in
            try CLIConfirmation.ask(
                summary, question: "Withdraw this change?", yes: yes, options: options
            )
        }
        try ScheduleWrite.report(
            outcome,
            unchanged: "No schedule change is waiting.",
            options: options
        )
    }

    func perform(
        store: CurfewSettingsStore, coordinator: ExternalPreferencesCoordinator, now: Date,
        policy: SchedulePolicyEngine = SchedulePolicyEngine(),
        confirm: (String) throws -> Bool
    ) throws -> ScheduleWrite.Outcome {
        let state = try ScheduleWrite.load(from: store)
        let next = ScheduleEdit.replacing(
            state.settings, with: state.settings.schedule,
            automaticScheduleEnabled: state.automaticScheduleEnabled, policy: policy, now: now
        )
        return try ScheduleWrite.save(
            ScheduleWrite.Outcome(before: state.settings, after: next, dryRun: dryRun),
            store: store, coordinator: coordinator, now: now, confirm: confirm
        )
    }
}
