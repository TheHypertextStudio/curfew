import ArgumentParser
import CurfewKit
import Foundation

struct DoctorCheck: Equatable {
    let name: String
    let outcome: String
    let message: String
    let action: String?

    init(name: String, outcome: String, message: String, action: String? = nil) {
        self.name = name
        self.outcome = outcome
        self.message = message
        self.action = action
    }
}

struct DoctorReport: Equatable {
    let checks: [DoctorCheck]
    var healthy: Bool {
        checks.allSatisfy { $0.outcome != "fail" }
    }
}

/// Diagnoses local Curfew state without writing to disk.
struct DoctorCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Inspect local settings, app status, helper state, and stores without editing."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        let report = Self.diagnose()
        if options.json {
            try CLIOutput.printJSON(
                Self.jsonObject(from: report),
                status: report.healthy ? "ok" : "error"
            )
        } else {
            try CLIText.print(Self.formatPlain(report), title: "Curfew doctor", options: options)
        }
        if !report.healthy {
            throw CLISilentExit(exitStatus: 1)
        }
    }

    static func diagnose(
        now: Date = Date(),
        settingsStore: CurfewSettingsStore = .production(),
        flavor: CurfewFlavor = .current,
        statusStore: CurfewObservedStatusStore = CurfewObservedStatusStore(),
        daemonStore: PrivilegedDaemonStateStore = PrivilegedDaemonStateStore(),
        supervisorStore: SupervisorHealthStore = .production(),
        breakGlassStore: BreakGlassStore = BreakGlassStore(),
        activityURL: URL = SharedPaths.activityDatabase,
        reflectionURL: URL = SharedPaths.reflectionDatabase
    ) -> DoctorReport {
        let loadedSettings = try? settingsStore.loadChecked()
        let checks = [
            checkSettings(settingsStore: settingsStore),
            checkSchedule(
                loadedSettings: loadedSettings,
                settingsStore: settingsStore,
                flavor: flavor
            ),
            checkApp(now: now, statusStore: statusStore),
            checkDaemon(now: now, daemonStore: daemonStore, supervisorStore: supervisorStore),
            checkBreakGlass(now: now, breakGlassStore: breakGlassStore),
            checkDatabases(activityURL: activityURL, reflectionURL: reflectionURL)
        ]
        return DoctorReport(checks: checks)
    }

    static func jsonObject(from report: DoctorReport) -> [String: Any] {
        [
            "healthy": report.healthy,
            "checks": report.checks.map { check in
                var item: [String: Any] = [
                    "name": check.name,
                    "outcome": check.outcome,
                    "message": check.message
                ]
                if let action = check.action {
                    item["action"] = action
                }
                return item
            }
        ]
    }

    static func formatPlain(_ report: DoctorReport) -> String {
        report.checks.map { check in
            if let action = check.action {
                return "[\(check.outcome)] \(check.name): \(check.message) (\(action))"
            }
            return "[\(check.outcome)] \(check.name): \(check.message)"
        }.joined(separator: "\n")
    }
}

private extension DoctorCommand {
    static func checkSettings(settingsStore: CurfewSettingsStore) -> DoctorCheck {
        do {
            let settings = try settingsStore.loadChecked()
            guard settings.hasCompletedInitialSetup else {
                return DoctorCheck(
                    name: "settings",
                    outcome: "warn",
                    message: "Initial setup is incomplete.",
                    action: "Open Curfew to finish setup."
                )
            }
            return DoctorCheck(
                name: "settings",
                outcome: "ok",
                message: "Saved settings and schedule are readable."
            )
        } catch {
            return DoctorCheck(
                name: "settings",
                outcome: "fail",
                message: "Saved settings or schedule data could not be read.",
                action: "Open Curfew to inspect settings; existing files were preserved."
            )
        }
    }

    static func checkSchedule(
        loadedSettings: CurfewSettings?,
        settingsStore: CurfewSettingsStore,
        flavor: CurfewFlavor
    ) -> DoctorCheck {
        guard let loadedSettings else {
            return DoctorCheck(
                name: "schedule",
                outcome: "warn",
                message: "Skipped schedule check because settings could not be read."
            )
        }
        let enabled = AutomaticScheduleConsentPolicy.isEnabled(
            savedConsent: settingsStore.loadAutomaticScheduleConsent(),
            hasCompletedInitialSetup: loadedSettings.hasCompletedInitialSetup,
            flavor: flavor
        )
        guard enabled else {
            return DoctorCheck(
                name: "schedule",
                outcome: "warn",
                message: "Automatic schedule enforcement is turned off.",
                action: "Turn it on in Curfew Settings when ready."
            )
        }
        return DoctorCheck(
            name: "schedule",
            outcome: "ok",
            message: loadedSettings.pendingScheduleChange == nil
                ? "Automatic schedule enforcement is active."
                : "Automatic schedule enforcement is active with a pending change."
        )
    }

    static func checkApp(
        now: Date,
        statusStore: CurfewObservedStatusStore
    ) -> DoctorCheck {
        guard let observed = statusStore.loadFresh(at: now) else {
            return DoctorCheck(
                name: "app",
                outcome: "warn",
                message: "Curfew app has not reported a recent observation.",
                action: "Open Curfew if enforcement should be active."
            )
        }
        switch observed.health.status {
        case "degraded":
            let code = observed.health.code ?? "enforcement_degraded"
            return DoctorCheck(
                name: "app",
                outcome: "fail",
                message: "Enforcement health is degraded (\(code)).",
                action: remediationAction(forHealthCode: code)
            )
        case "paused":
            return DoctorCheck(
                name: "app",
                outcome: "warn",
                message: "Privileged helper maintenance paused enforcement."
            )
        default:
            return checkAvailableAppObservation(observed)
        }
    }

    static func checkAvailableAppObservation(
        _ observed: CurfewObservedStatus
    ) -> DoctorCheck {
        if observed.unavailableReason == "curfew_off" {
            return DoctorCheck(
                name: "app",
                outcome: "warn",
                message: "Curfew app is running with enforcement turned off."
            )
        }
        if observed.unavailableReason == "another_curfew_enforces" {
            return DoctorCheck(
                name: "app",
                outcome: "ok",
                message: "Another Curfew build owns enforcement on this Mac."
            )
        }
        return DoctorCheck(
            name: "app",
            outcome: "ok",
            message: "Curfew app observation is fresh (phase: \(observed.phase))."
        )
    }

    static func checkDaemon(
        now: Date,
        daemonStore: PrivilegedDaemonStateStore,
        supervisorStore: SupervisorHealthStore
    ) -> DoctorCheck {
        let daemonStatus: PrivilegedDaemonStatus?
        do {
            daemonStatus = try daemonStore.load()
        } catch {
            return DoctorCheck(
                name: "daemon",
                outcome: "fail",
                message: "Privileged daemon state file is unreadable."
            )
        }
        let supervisorRecord: SupervisorHealthRecord?
        do {
            supervisorRecord = try supervisorStore.load()
        } catch {
            return DoctorCheck(
                name: "daemon",
                outcome: "fail",
                message: "Supervisor health record is unreadable."
            )
        }
        if daemonStatus?.shutdownIssued == true {
            return DoctorCheck(
                name: "daemon",
                outcome: "warn",
                message: "Privileged daemon recorded an issued shutdown.",
                action: "Use sudo curfew-ctl break-glass --reason \"...\" if emergency cancel is needed."
            )
        }
        if let failure = supervisorRecord?.launchFailure {
            return DoctorCheck(
                name: "daemon",
                outcome: "warn",
                message: "Supervisor recorded a launch failure: \(failure)."
            )
        }
        if let supervisorRecord, !supervisorRecord.isFresh(at: now) {
            return DoctorCheck(
                name: "daemon",
                outcome: "warn",
                message: "Supervisor health check is stale."
            )
        }
        return DoctorCheck(
            name: "daemon",
            outcome: "ok",
            message: "Daemon and supervisor state look healthy."
        )
    }

    static func checkBreakGlass(
        now: Date,
        breakGlassStore: BreakGlassStore
    ) -> DoctorCheck {
        if let release = breakGlassStore.activeRelease(now: now) {
            let timestamp = ISO8601DateFormatter().string(from: release.issuedAt)
            return DoctorCheck(
                name: "break_glass",
                outcome: "warn",
                message: "Emergency break-glass release is active (issued \(timestamp)).",
                action: "Revoke with sudo curfew-ctl break-glass --revoke when resolved."
            )
        }
        return DoctorCheck(
            name: "break_glass",
            outcome: "ok",
            message: "No active emergency break-glass release."
        )
    }

    static func checkDatabases(activityURL: URL, reflectionURL: URL) -> DoctorCheck {
        do {
            let activity = try openActivityStore(at: activityURL)
            let reflections = try openReflectionStore(at: reflectionURL)
            if activity == nil, reflections == nil {
                return DoctorCheck(
                    name: "databases",
                    outcome: "ok",
                    message: "No activity or reflection databases created yet."
                )
            }
            return DoctorCheck(
                name: "databases",
                outcome: "ok",
                message: "Activity and reflection stores are readable."
            )
        } catch {
            return DoctorCheck(
                name: "databases",
                outcome: "fail",
                message: "Activity or reflection SQLite database could not be read.",
                action: "Inspect permissions or disk health without deleting existing files."
            )
        }
    }

    static func remediationAction(forHealthCode code: String) -> String {
        switch code {
        case "no_accessibility", "tap_down":
            "Grant Accessibility access in System Settings or restore shortcut blocking in Curfew."
        case "secure_input":
            "Exit Secure Keyboard Entry in the foreground app."
        case "helper_unauthorized":
            "Reinstall Curfew from the official release."
        case "helper_stale":
            "Quit and reopen Curfew."
        default:
            "Open Curfew Settings under Protection to repair the helper."
        }
    }
}
