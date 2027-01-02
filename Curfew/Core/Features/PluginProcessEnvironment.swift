import Foundation

/// Builds subprocess environments and executable bindings for user-installed
/// Curfew plugins so bare tool names resolve cleanly under LaunchServices.
enum PluginProcessEnvironment {
    private static let fallbackPathSuffix: [String] = [
        ".local/bin",
        ".local/share/mise/shims"
    ]

    private static let systemPathEntries: [String] = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin"
    ]

    static func augmentedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory(),
        extra: [String: String] = [:]
    ) -> [String: String] {
        var environment = base
        for (key, value) in extra {
            environment[key] = value
        }

        var entries: [String] = []
        var seen: Set<String> = []
        func appendIfNew(_ entry: String) {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            entries.append(trimmed)
        }

        if let existing = base["PATH"] {
            for part in existing.split(separator: ":") {
                appendIfNew(String(part))
            }
        }
        let homeURL = URL(fileURLWithPath: homeDirectory, isDirectory: true)
        for suffix in fallbackPathSuffix {
            appendIfNew(homeURL.appendingPathComponent(suffix, isDirectory: true).path)
        }
        for entry in systemPathEntries {
            appendIfNew(entry)
        }

        environment["PATH"] = entries.joined(separator: ":")
        return environment
    }

    static func configure(
        _ process: Process,
        command: String,
        arguments: [String],
        folder: URL,
        environment: [String: String]
    ) {
        if command.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = arguments
        } else if command.hasPrefix("./") || command.hasPrefix("../") {
            process.executableURL = URL(fileURLWithPath: command, relativeTo: folder)
                .standardizedFileURL
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [command] + arguments
        }
        process.currentDirectoryURL = folder
        process.environment = environment
    }
}
