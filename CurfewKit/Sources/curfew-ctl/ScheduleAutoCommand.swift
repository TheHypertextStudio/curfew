import ArgumentParser
import CurfewKit
import Foundation

/// Opts this Mac into locking on its saved weekly schedule, with the same
/// refusals as the Schedule window's turn-on button. It deliberately has no
/// off switch: the app offers none after setup, so the terminal must not.
struct ScheduleAutoCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "auto",
        abstract: "Start locking this Mac on the saved weekly schedule.",
        discussion: """
        The weekly schedule cannot be turned off again from the terminal or from Curfew Settings.
        """
    )

    @Flag(name: [.long, .customShort("n")], help: "Show the change without saving it.")
    var dryRun = false
    @Flag(
        name: [.long, .customShort("y")],
        help: "Turn it on without asking, even if it locks now."
    )
    var yes = false
    @OptionGroup var options: CLIOptions

    struct Outcome {
        let locksNow: Bool
        let saved: Bool
        let dryRun: Bool
    }

    func run() throws {
        let outcome = try perform(
            store: .production(), coordinator: ExternalPreferencesCoordinator(), now: Date()
        ) { summary in
            try CLIConfirmation.ask(
                summary, question: "Turn on the weekly schedule?", yes: yes, options: options
            )
        }
        if options.json {
            try CLIOutput.printJSON([
                "automatic_schedule_enabled": outcome.saved || outcome.dryRun,
                "locks_now": outcome.locksNow,
                "changed": true,
                "saved": outcome.saved,
                "dry_run": outcome.dryRun
            ])
            return
        }
        let lockNote = outcome.locksNow ? " This Mac locks right away." : ""
        let message = if outcome.saved {
            "The weekly schedule is on. Curfew locks this Mac on its saved rules." + lockNote
        } else if outcome.dryRun {
            "Dry run. Nothing was saved. Turning the weekly schedule on starts locking this Mac " +
                "on its saved rules." + lockNote
        } else {
            "Nothing was saved."
        }
        try CLIText.print(message, title: "Weekly schedule", options: options)
    }

    /// Asks `confirm` only when arming would lock this Mac within a minute,
    /// which is when the Schedule window asks too.
    func perform(
        store: CurfewSettingsStore, coordinator: ExternalPreferencesCoordinator, now: Date,
        engine: CurfewEnforcementEngine = CurfewEnforcementEngine(),
        confirm: (String) throws -> Bool
    ) throws -> Outcome {
        let state = try ScheduleWrite.load(from: store)
        guard !state.automaticScheduleEnabled else {
            throw CLIError(
                "state.unavailable",
                "The weekly schedule is already on.",
                exitStatus: 69
            )
        }
        guard state.settings.pendingScheduleChange == nil else {
            throw CLIError(
                "state.unavailable", "A schedule change is waiting to take effect.",
                action: "Run curfew-ctl schedule cancel, or turn the schedule on after the change applies.",
                exitStatus: 69
            )
        }
        let locksNow = Self.locksOnArming(state.settings, at: now, engine: engine)
        if dryRun {
            return Outcome(locksNow: locksNow, saved: false, dryRun: true)
        }
        if locksNow, try !confirm(Self.immediateLockWarning) {
            return Outcome(locksNow: true, saved: false, dryRun: false)
        }
        store.saveAutomaticScheduleConsent(true)
        try coordinator.markChanged()
        return Outcome(locksNow: locksNow, saved: true, dryRun: false)
    }

    static let immediateLockWarning =
        "The saved schedule is in a curfew window now, so this Mac locks right away."

    /// The terminal cannot see today's worked hours, extensions or overrides,
    /// so it judges by clock time alone, with the app's one-minute margin.
    private static func locksOnArming(
        _ settings: CurfewSettings, at now: Date, engine: CurfewEnforcementEngine
    ) -> Bool {
        [now, now.addingTimeInterval(60)].contains { instant in
            engine.evaluate(
                at: instant, schedule: settings.schedule, extensionMinutesGrantedToday: 0,
                overrideUntil: nil, warningIntervals: settings.warningIntervals
            ).phase == .locked
        }
    }
}
