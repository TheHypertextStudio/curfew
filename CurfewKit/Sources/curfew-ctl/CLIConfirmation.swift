import ArgumentParser
import Darwin

/// The `[y/N]` gate that settings writes share.
enum CLIConfirmation {
    /// A JSON or `--no-input` caller without `--yes` fails instead of waiting
    /// on a prompt nobody can see.
    static func ask(
        _ summary: String, question: String, yes: Bool, options: CLIOptions
    ) throws -> Bool {
        if yes {
            return true
        }
        guard !options.json, !options.noInput,
              isatty(STDIN_FILENO) == 1, isatty(STDERR_FILENO) == 1 else {
            throw ValidationError("Pass --yes to save without a terminal prompt.")
        }
        CLIText.diagnostic(summary + "\n\(question) [y/N]")
        return ["y", "yes"].contains(readLine()?.lowercased() ?? "")
    }
}
