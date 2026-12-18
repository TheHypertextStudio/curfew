import ArgumentParser
import CurfewKit
import Darwin
import Foundation

struct AccountCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "account",
        abstract: "Show this Mac's Curfew account connection or connect it over SSH.",
        subcommands: [AccountStatusCommand.self, AccountEnrollCommand.self],
        defaultSubcommand: AccountStatusCommand.self
    )
}

struct AccountStatusCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Show whether this Mac is connected to a Curfew account."
    )

    @OptionGroup var options: CLIOptions

    func run() throws {
        let settings = try loadSettings()
        if options.json {
            try CLIOutput.printJSON(Self.object(settings: settings))
        } else {
            try CLIText.print(
                Self.formatPlain(settings: settings),
                title: "Account",
                options: options
            )
        }
    }

    static func object(settings: CurfewSettings) throws -> [String: Any] {
        let account = settings.accountSync
        guard let enrollment = account.enrollment else { return ["enrolled": false] }
        return [
            "enrolled": true,
            "device_id": enrollment.deviceID.uuidString,
            "key_epoch": enrollment.keyEpoch,
            "enrolled_at": ISO8601DateFormatter().string(from: enrollment.enrolledAt),
            "morning_release": account.releasePolicy?.kind.rawValue ?? "schedule"
        ]
    }

    static func formatPlain(settings: CurfewSettings) -> String {
        let account = settings.accountSync
        guard let enrollment = account.enrollment else {
            return "Not connected to a Curfew account.\n" +
                "Connect this Mac in Curfew Settings, or over SSH with curfew-ctl account enroll."
        }
        let release = switch account.releasePolicy?.kind {
        case .wakeCampaign: "wake campaign"
        case .fixedUnlock: "fixed unlock time"
        case nil: "this Mac's schedule"
        }
        return """
        Connected to a Curfew account.
        Device: \(enrollment.deviceID.uuidString)
        Connected at: \(ISO8601DateFormatter().string(from: enrollment.enrolledAt))
        Morning release: \(release)
        """
    }
}

/// Connects this Mac to a Curfew account from a terminal, usually over SSH.
///
/// Enrollment needs the app's Keychain items, device keys, and OAuth flow, so
/// the command hands the terminal to the app bundled with it (`--ssh-enroll`)
/// instead of reimplementing any of it. The running app adopts the result.
struct AccountEnrollCommand: ParsableCommand {
    static var configuration = CommandConfiguration(
        commandName: "enroll",
        abstract: "Connect this Mac to a Curfew account from an interactive terminal.",
        discussion: """
        Prints a link to approve on another Mac, then asks for the final Open Curfew \
        link and, when needed, your Recovery Key. Secrets are read from the terminal \
        and never accepted as arguments.
        """
    )

    @Flag(name: [.long, .customShort("n")], help: "Show the command that would run.")
    var dryRun = false
    @OptionGroup var options: CLIOptions

    func run() throws {
        let cli = try CLIExecutable.location()
        let interactive = !options.json && !options.noInput &&
            isatty(STDIN_FILENO) == 1 && isatty(STDERR_FILENO) == 1
        guard let status = try enroll(cli: cli, interactive: interactive, launch: Self.launch)
        else {
            try CLIText.print(plan(cli: cli), title: "Account enrollment", options: options)
            return
        }
        if status != 0 {
            throw CLISilentExit(exitStatus: status)
        }
    }

    func plan(cli: URL) throws -> String {
        try "Would run \(Self.appExecutable(forCLI: cli).path) --ssh-enroll."
    }

    /// Returns the enrollment's exit status, or `nil` for a preview.
    func enroll(
        cli: URL,
        interactive: Bool,
        launch: (URL, [String]) throws -> Int32
    ) throws -> Int32? {
        let app = try Self.appExecutable(forCLI: cli)
        if dryRun {
            return nil
        }
        guard interactive else {
            throw CLIError(
                "usage.invalid_arguments",
                "Account enrollment needs an interactive terminal.",
                action: "Run curfew-ctl account enroll in a terminal or an ssh -t session.",
                exitStatus: 64
            )
        }
        return try launch(app, ["--ssh-enroll"])
    }

    static func appExecutable(forCLI cli: URL) throws -> URL {
        let contents = cli.deletingLastPathComponent().deletingLastPathComponent()
        let bundleURL = contents.deletingLastPathComponent()
        guard cli.deletingLastPathComponent().lastPathComponent == "Resources",
              contents.lastPathComponent == "Contents",
              bundleURL.pathExtension == "app",
              let executable = Bundle(url: bundleURL)?.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path)
        else {
            throw CLIError(
                "state.unavailable",
                "This curfew-ctl is not inside Curfew.app, so it cannot run account enrollment.",
                action: "Use the curfew-ctl installed with Curfew. Run curfew-ctl setup to link it.",
                exitStatus: 69
            )
        }
        return executable
    }

    private static func launch(_ executable: URL, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
