import ArgumentParser
import CurfewKit
import Foundation

struct SunriseStepsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "steps",
        abstract: "Inspect or reorder Sunrise morning steps.",
        subcommands: [SunriseStepsListCommand.self, SunriseStepsSetCommand.self],
        defaultSubcommand: SunriseStepsListCommand.self
    )
}

struct SunriseStepsListCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "List resolved Sunrise steps in order."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        if options.json {
            try CLIOutput.printJSON(Self.jsonObject())
        } else {
            try CLIText.print(Self.formatPlain(), title: "Sunrise steps", options: options)
        }
    }

    static func jsonObject(
        settingsStore: CurfewSettingsStore = .production()
    ) throws -> [String: Any] {
        _ = try settingsStore.loadChecked()
        let reflection = settingsStore.loadReflectionConfiguration()
        let sunrise = SunrisePreferencesStore(defaults: settingsStore.storageDefaults).load()
        let steps = SunriseSteps.resolve(
            stored: sunrise.steps,
            morningPrompts: reflection.morningPrompts
        )
        return [
            "steps": steps.enumerated().map { index, step in
                sunriseStepJSON(step, position: index + 1, prompts: reflection.morningPrompts)
            }
        ]
    }

    static func formatPlain(
        settingsStore: CurfewSettingsStore = .production()
    ) throws -> String {
        _ = try settingsStore.loadChecked()
        let reflection = settingsStore.loadReflectionConfiguration()
        let sunrise = SunrisePreferencesStore(defaults: settingsStore.storageDefaults).load()
        let steps = SunriseSteps.resolve(
            stored: sunrise.steps,
            morningPrompts: reflection.morningPrompts
        )
        return steps.enumerated().map { index, step in
            let state = step.isEnabled ? "on" : "off"
            let req = step.isRequired ? ", required" : ""
            let id = sunriseStepIdentifier(step.kind)
            let title = sunriseStepTitle(step, prompts: reflection.morningPrompts)
            return "\(index + 1). \(id) — \(title) [\(state)\(req)]"
        }.joined(separator: "\n")
    }
}

struct SunriseStepsSetCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Enable, require, or reorder a Sunrise step."
    )

    @Argument(help: "Step ID (last-night, one-thing, readiness, or question UUID).")
    var step: String

    @Option(help: "Turn the step on or off (true/false or on/off).")
    var enabled: String?

    @Option(help: "Require the step before dismissing Sunrise (true/false or on/off).")
    var required: String?

    @Option(help: "Move the step to a 1-based position.")
    var position: Int?

    @Flag(name: .shortAndLong, help: "Preview changes without writing settings.")
    var dryRun = false

    @OptionGroup var options: CLIOptions

    func run() throws {
        let result = try apply()
        if options.json {
            try CLIOutput.printJSON(result)
            return
        }
        let prefix = dryRun ? "Preview: updated Sunrise step" : "Updated Sunrise step"
        try CLIText.print("\(prefix) \(step).", title: "Sunrise steps", options: options)
    }

    func apply(
        settingsStore: CurfewSettingsStore = .production(),
        coordinator: ExternalPreferencesCoordinator = ExternalPreferencesCoordinator()
    ) throws -> [String: Any] {
        guard enabled != nil || required != nil || position != nil else {
            throw CLIError(
                "usage.invalid_arguments",
                "Specify --enabled, --required, or --position.",
                exitStatus: 64
            )
        }
        let enabledValue = try enabled.map { try parseCLIBoolean($0, option: "--enabled") }
        let requiredValue = try required.map { try parseCLIBoolean($0, option: "--required") }
        _ = try settingsStore.loadChecked()
        let reflection = settingsStore.loadReflectionConfiguration()
        let sunriseStore = SunrisePreferencesStore(defaults: settingsStore.storageDefaults)
        var sunrise = sunriseStore.load()
        let steps = try updatedSteps(
            from: sunrise.steps,
            morningPrompts: reflection.morningPrompts,
            enabledValue: enabledValue,
            requiredValue: requiredValue
        )

        if !dryRun {
            sunrise.steps = steps
            sunriseStore.save(sunrise)
            try coordinator.markChanged()
        }
        return [
            "dry_run": dryRun,
            "steps": steps.enumerated().map { index, entry in
                sunriseStepJSON(entry, position: index + 1, prompts: reflection.morningPrompts)
            }
        ]
    }

    private func updatedSteps(
        from stored: [SunriseStep]?,
        morningPrompts: [ReflectionPrompt],
        enabledValue: Bool?,
        requiredValue: Bool?
    ) throws -> [SunriseStep] {
        var steps = SunriseSteps.resolve(stored: stored, morningPrompts: morningPrompts)
        let currentIndex = try targetStepIndex(in: steps)
        var updated = steps[currentIndex]
        if updated.kind == .lastNightNote, requiredValue == true {
            throw CLIError(
                "usage.invalid_arguments",
                "The evening note cannot be marked required.",
                exitStatus: 64
            )
        }
        if let enabledValue {
            updated.isEnabled = enabledValue
        }
        if let requiredValue {
            updated.isRequired = requiredValue
        }
        steps[currentIndex] = updated
        if let position {
            guard (1 ... steps.count).contains(position) else {
                throw CLIError(
                    "usage.invalid_arguments",
                    "--position must be between 1 and \(steps.count).",
                    exitStatus: 64
                )
            }
            let moving = steps.remove(at: currentIndex)
            steps.insert(moving, at: position - 1)
        }
        return steps
    }

    private func targetStepIndex(in steps: [SunriseStep]) throws -> Int {
        let normalized = step.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let match = steps.firstIndex(where: { sunriseStepIdentifier($0.kind) == normalized }) {
            return match
        }
        throw CLIError(
            "usage.invalid_arguments",
            "Unknown Sunrise step '\(step)'.",
            action: "Run curfew-ctl sunrise steps list to see valid step IDs.",
            exitStatus: 64
        )
    }
}

func sunriseStepIdentifier(_ kind: SunriseStepKind) -> String {
    switch kind {
    case .lastNightNote: "last-night"
    case .oneThing: "one-thing"
    case .readiness: "readiness"
    case .dailyPlan: "daily-plan"
    case .question(let id): id.uuidString.lowercased()
    }
}

func sunriseStepTitle(_ step: SunriseStep, prompts: [ReflectionPrompt]) -> String {
    switch step.kind {
    case .lastNightNote: "Evening note"
    case .oneThing: SunriseVoice.question
    case .readiness: prompts.first { $0.id == JournalPromptIDs.readiness }?.text
        ?? SunriseVoice.readiness
    case .dailyPlan: "Daily plan"
    case .question(let id): prompts.first { $0.id == id }?.text ?? id.uuidString
    }
}

func sunriseStepJSON(
    _ step: SunriseStep,
    position: Int,
    prompts: [ReflectionPrompt]
) -> [String: Any] {
    [
        "id": sunriseStepIdentifier(step.kind),
        "title": sunriseStepTitle(step, prompts: prompts),
        "enabled": step.isEnabled,
        "required": step.isRequired,
        "position": position
    ]
}
