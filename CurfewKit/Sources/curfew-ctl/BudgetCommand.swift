import ArgumentParser
import CurfewKit
import Foundation

/// The older name for `limits show`, kept so existing scripts still work.
/// It also owns the persisted usage counters both commands report.
struct BudgetCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "budget",
        abstract: "Show weekly limits and what remains (same as limits show)."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        try LimitsShowCommand.show(options: options)
    }

    static func snapshot(
        settings: CurfewSettings,
        store: EnforcementRuntimeStateStore,
        now: Date,
        calendar: Calendar
    ) throws -> [String: Any] {
        let trackers = try trackers(settings: settings, store: store, now: now, calendar: calendar)
        return try jsonObject(
            settings: settings,
            extensions: trackers.extensions,
            overrides: trackers.overrides
        )
    }

    static func trackers(
        settings: CurfewSettings,
        store: EnforcementRuntimeStateStore,
        now: Date,
        calendar: Calendar
    ) throws -> (extensions: ExtensionBudgetTracker, overrides: ExtensionBudgetTracker) {
        guard let state = try store.load() else {
            throw CLIError(
                "state.unavailable",
                "No grant history is available. " +
                    "Open Curfew and complete setup before reading budgets.",
                exitStatus: 69
            )
        }
        let extensions = ExtensionBudgetTracker(
            weeklyLimit: settings.extensionWeeklyLimit,
            extensionMinutes: settings.extensionDurationMinutes,
            resetWeekday: settings.resetWeekday,
            calendar: calendar,
            seedLastResetBoundary: state.extensionResetBoundary,
            seedUsedCount: state.extensionUses
        )
        let overrides = ExtensionBudgetTracker(
            weeklyLimit: settings.overrideWeeklyLimit,
            extensionMinutes: settings.overrideDurationMinutes,
            resetWeekday: settings.resetWeekday,
            calendar: calendar,
            seedLastResetBoundary: state.overrideResetBoundary,
            seedUsedCount: state.overrideUses
        )
        extensions.resetIfNeeded(at: now)
        overrides.resetIfNeeded(at: now)
        return (extensions, overrides)
    }

    private static func jsonObject(
        settings: CurfewSettings,
        extensions: ExtensionBudgetTracker,
        overrides: ExtensionBudgetTracker
    ) throws -> [String: Any] {
        try [
            "extensions": [
                "used": extensions.usedCount,
                "remaining": extensions.remaining,
                "weekly_limit": extensions.weeklyLimit,
                "duration_seconds": CLIOutput.durationSeconds(extensions.extensionMinutes)
            ],
            "overrides": [
                "used": overrides.usedCount,
                "remaining": overrides.remaining,
                "weekly_limit": overrides.weeklyLimit,
                "duration_seconds": CLIOutput.durationSeconds(overrides.extensionMinutes)
            ],
            "reset_weekday": settings.resetWeekday.shortName
        ]
    }
}
