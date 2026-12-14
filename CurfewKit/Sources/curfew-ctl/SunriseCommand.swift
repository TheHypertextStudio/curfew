import ArgumentParser
import CurfewKit
import Foundation

struct SunriseCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "sunrise",
        abstract: "Inspect or update morning Sunrise and wake settings.",
        subcommands: [
            SunriseShowCommand.self,
            SunriseSetCommand.self,
            SunriseStepsCommand.self
        ],
        defaultSubcommand: SunriseShowCommand.self
    )
}

struct SunriseShowCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "show",
        abstract: "Show current Sunrise and wake settings."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        if options.json {
            try CLIOutput.printJSON(Self.jsonObject())
        } else {
            try CLIText.print(Self.formatPlain(), title: "Sunrise", options: options)
        }
    }

    static func jsonObject(
        settingsStore: CurfewSettingsStore = .production()
    ) throws -> [String: Any] {
        _ = try settingsStore.loadChecked()
        let defaults = settingsStore.storageDefaults
        let reflection = settingsStore.loadReflectionConfiguration()
        let appearance = RestAppearancePreferencesStore(defaults: defaults).load()
        let sunrise = SunrisePreferencesStore(defaults: defaults).load()
        let steps = SunriseSteps.resolve(
            stored: sunrise.steps,
            morningPrompts: reflection.morningPrompts
        )
        return try payload(
            morningEnabled: reflection.morningEnabled,
            appearance: appearance,
            shortcut: sunrise.shortcut,
            steps: steps,
            prompts: reflection.morningPrompts
        )
    }

    static func formatPlain(
        settingsStore: CurfewSettingsStore = .production()
    ) throws -> String {
        _ = try settingsStore.loadChecked()
        let defaults = settingsStore.storageDefaults
        let reflection = settingsStore.loadReflectionConfiguration()
        let appearance = RestAppearancePreferencesStore(defaults: defaults).load()
        let sunrise = SunrisePreferencesStore(defaults: defaults).load()
        let steps = SunriseSteps.resolve(
            stored: sunrise.steps,
            morningPrompts: reflection.morningPrompts
        )
        var lines = [
            "Sunrise: \(reflection.morningEnabled ? "on" : "off")",
            "Wake: \(appearance.sunriseWakeEnabled ? "on" : "off")",
            "Lead time: \(appearance.sunriseLeadMinutes) min",
            "On battery: \(appearance.sunriseOnBatteryEnabled ? "yes" : "no")"
        ]
        if let shortcut = sunrise.shortcut {
            lines.append("Shortcut: \(shortcut.name) (\(shortcut.identifier))")
        }
        lines.append("Steps:")
        for (index, step) in steps.enumerated() {
            let state = step.isEnabled ? "on" : "off"
            let req = step.isRequired ? ", required" : ""
            lines
                .append(
                    "  \(index + 1). \(sunriseStepTitle(step, prompts: reflection.morningPrompts)) [\(state)\(req)]"
                )
        }
        return lines.joined(separator: "\n")
    }

    static func payload(
        morningEnabled: Bool,
        appearance: RestAppearancePreferences,
        shortcut: SunriseShortcut?,
        steps: [SunriseStep],
        prompts: [ReflectionPrompt]
    ) throws -> [String: Any] {
        var obj: [String: Any] = try [
            "enabled": morningEnabled,
            "wake_enabled": appearance.sunriseWakeEnabled,
            "lead_seconds": CLIOutput.durationSeconds(appearance.sunriseLeadMinutes),
            "on_battery": appearance.sunriseOnBatteryEnabled,
            "steps": steps.enumerated().map { index, step in
                sunriseStepJSON(step, position: index + 1, prompts: prompts)
            }
        ]
        if let shortcut {
            obj["shortcut"] = ["id": shortcut.identifier, "name": shortcut.name]
        }
        return obj
    }
}

struct SunriseSetCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Update Sunrise, wake timing, battery behavior, or morning shortcut."
    )

    @Option(help: "Turn the Sunrise gate on or off (true/false or on/off).")
    var enabled: String?

    @Option(help: "Turn Sunrise display wake on or off (true/false or on/off).")
    var wake: String?

    @Option(help: "Minutes of brightening before unlock (0 to 60).")
    var leadMinutes: Int?

    @Option(help: "Allow Sunrise display wake while on battery (true/false or on/off).")
    var onBattery: String?

    @Option(help: "Apple Shortcut identifier to run after Sunrise.")
    var shortcutId: String?

    @Option(help: "Apple Shortcut display name.")
    var shortcutName: String?

    @Flag(help: "Clear the configured morning shortcut.")
    var clearShortcut = false

    @Flag(name: .shortAndLong, help: "Preview changes without writing settings.")
    var dryRun = false

    @OptionGroup var options: CLIOptions

    func run() throws {
        let result = try apply()
        if options.json {
            try CLIOutput.printJSON(result)
            return
        }
        let prefix = dryRun ? "Preview: Sunrise" : "Updated Sunrise"
        let enabledText = (result["enabled"] as? Bool == true) ? "on" : "off"
        let wakeText = (result["wake_enabled"] as? Bool == true) ? "on" : "off"
        let lead = (result["lead_seconds"] as? Int ?? 0) / 60
        try CLIText.print(
            "\(prefix) (\(enabledText), wake: \(wakeText), lead: \(lead) min).",
            title: "Sunrise",
            options: options
        )
    }

    func apply(
        settingsStore: CurfewSettingsStore = .production(),
        coordinator: ExternalPreferencesCoordinator = ExternalPreferencesCoordinator()
    ) throws -> [String: Any] {
        let parsed = try validatedInputs()
        _ = try settingsStore.loadChecked()
        let defaults = settingsStore.storageDefaults

        var reflection = settingsStore.loadReflectionConfiguration()
        if let enabledValue = parsed.enabled {
            reflection.morningEnabled = enabledValue
        }

        let appearanceStore = RestAppearancePreferencesStore(defaults: defaults)
        let nextAppearance = appearanceStore.load().withSunriseWake(
            enabled: parsed.wake,
            leadMinutes: leadMinutes,
            onBattery: parsed.onBattery
        )

        let sunriseStore = SunrisePreferencesStore(defaults: defaults)
        var sunrise = sunriseStore.load()
        if clearShortcut {
            sunrise.shortcut = nil
        } else if let shortcutId {
            let cleanName = shortcutName?.trimmingCharacters(in: .whitespacesAndNewlines)
            sunrise.shortcut = SunriseShortcut(
                identifier: shortcutId,
                name: (cleanName?.isEmpty == false ? cleanName : nil) ?? shortcutId
            )
        }

        if !dryRun {
            if parsed.enabled != nil {
                settingsStore.saveReflectionConfiguration(reflection)
            }
            if parsed.wake != nil || leadMinutes != nil || parsed.onBattery != nil {
                appearanceStore.save(nextAppearance)
            }
            if clearShortcut || shortcutId != nil {
                sunriseStore.save(sunrise)
            }
            try coordinator.markChanged()
        }

        let steps = SunriseSteps.resolve(
            stored: sunrise.steps,
            morningPrompts: reflection.morningPrompts
        )
        var payload = try SunriseShowCommand.payload(
            morningEnabled: reflection.morningEnabled,
            appearance: nextAppearance,
            shortcut: sunrise.shortcut,
            steps: steps,
            prompts: reflection.morningPrompts
        )
        payload["dry_run"] = dryRun
        return payload
    }

    private struct ValidatedInputs {
        let enabled: Bool?
        let wake: Bool?
        let onBattery: Bool?
    }

    private func validatedInputs() throws -> ValidatedInputs {
        let hasAny = enabled != nil || wake != nil || leadMinutes != nil || onBattery != nil ||
            shortcutId != nil || shortcutName != nil || clearShortcut
        guard hasAny else {
            throw CLIError(
                "usage.invalid_arguments",
                "Specify at least one Sunrise option to update.",
                action: "Run curfew-ctl sunrise set --help to see available options.",
                exitStatus: 64
            )
        }
        if clearShortcut, shortcutId != nil || shortcutName != nil {
            throw CLIError(
                "usage.invalid_arguments",
                "--clear-shortcut cannot be combined with shortcut options.",
                exitStatus: 64
            )
        }
        if shortcutName != nil, shortcutId == nil {
            throw CLIError(
                "usage.invalid_arguments",
                "--shortcut-name requires --shortcut-id.",
                exitStatus: 64
            )
        }
        if let leadMinutes, !(0 ... 60).contains(leadMinutes) {
            throw CLIError(
                "usage.invalid_arguments",
                "--lead-minutes must be between 0 and 60.",
                exitStatus: 64
            )
        }
        return try ValidatedInputs(
            enabled: enabled.map { try parseCLIBoolean($0, option: "--enabled") },
            wake: wake.map { try parseCLIBoolean($0, option: "--wake") },
            onBattery: onBattery.map { try parseCLIBoolean($0, option: "--on-battery") }
        )
    }
}

func parseCLIBoolean(_ raw: String, option: String) throws -> Bool {
    switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "true", "on", "yes", "1":
        return true
    case "false", "off", "no", "0":
        return false
    default:
        throw CLIError(
            "usage.invalid_arguments",
            "Invalid boolean '\(raw)' for \(option). Use true/false or on/off.",
            exitStatus: 64
        )
    }
}
