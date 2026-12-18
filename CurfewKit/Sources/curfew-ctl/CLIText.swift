import ArgumentParser
import Darwin
import Foundation

enum CLIText {
    static func print(
        _ text: String, title: String, options: CLIOptions,
        page: Bool = false, preformatted: Bool = false
    ) throws {
        if options.json {
            Swift.print(text)
            return
        }
        let environment = ProcessInfo.processInfo.environment
        let terminal = isatty(STDOUT_FILENO) == 1
        var size = winsize()
        _ = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size)
        let width = proseWidth(columns: environment["COLUMNS"], terminalColumns: Int(size.ws_col))
        let rows = Int(environment["LINES"] ?? "") ?? (size.ws_row > 0 ? Int(size.ws_row) : 24)
        let result = preformatted ? text : render(
            text, title: title, terminal: terminal, width: width,
            color: colorEnabled(
                terminal: terminal,
                noColor: options.noColor,
                environment: environment
            )
        )
        if page, shouldPage(
            result,
            streams: (stdout: terminal, stdin: isatty(STDIN_FILENO) == 1),
            rows: rows,
            noPager: options.noPager || options.noInput,
            environment: environment
        ) {
            try pageResult(result, environment: environment)
        } else {
            Swift.print(result)
        }
    }

    static func diagnostic(_ text: String) {
        let environment = ProcessInfo.processInfo.environment
        var size = winsize()
        _ = ioctl(STDERR_FILENO, TIOCGWINSZ, &size)
        let width = proseWidth(columns: environment["COLUMNS"], terminalColumns: Int(size.ws_col))
        let terminal = isatty(STDERR_FILENO) == 1
        let result = render(text, title: "Curfew", terminal: terminal, width: width, color: false)
        FileHandle.standardError.write(Data((result + "\n").utf8))
    }

    /// Lines longer than this are hard to read on a wide terminal, so prose
    /// stops here even when the window is wider.
    static let maximumProseWidth = 80

    /// The Studio CLI standard's width (`COLUMNS`, then the terminal, then 80),
    /// never wider than ``maximumProseWidth``.
    static func proseWidth(columns: String?, terminalColumns: Int?) -> Int {
        let detected = columns.flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
            ?? terminalColumns.flatMap { $0 > 0 ? $0 : nil }
            ?? maximumProseWidth
        return min(detected, maximumProseWidth)
    }

    static func render(
        _ text: String,
        title: String,
        terminal: Bool,
        width: Int,
        color: Bool
    ) -> String {
        guard terminal else { return text }
        let heading = color ? "\u{1B}[1m\(title)\u{1B}[0m" : title
        let lines = text.components(separatedBy: .newlines).map { line -> String in
            guard !line.isEmpty else { return "" }
            let existing = String(line.prefix(while: { $0 == " " }))
            let margin = "  " + existing
            // An indented line is a command or example to copy, so it stays whole.
            if existing.count >= 4 { return margin + line.dropFirst(existing.count) }
            return wrap(String(line.dropFirst(existing.count)), width: max(1, width - margin.count))
                .map { margin + $0 }.joined(separator: "\n")
        }
        return heading + "\n\n" + lines.joined(separator: "\n")
    }

    static func shouldPage(
        _ text: String,
        streams: (stdout: Bool, stdin: Bool),
        rows: Int,
        noPager: Bool,
        environment: [String: String]
    ) -> Bool {
        let automated = environment["CI"]
            .map { !["false", "0"].contains($0.lowercased()) } ?? false
        return streams.stdout && streams
            .stdin && !noPager && !automated && environment["CURFEW_NO_INPUT"] != "1" &&
            environment["PAGER"] != "" && environment["TERM"] != "dumb" &&
            text.components(separatedBy: .newlines).count > max(1, rows - 1)
    }

    static func colorEnabled(terminal: Bool, noColor: Bool, environment: [String: String]) -> Bool {
        if let value = environment["NO_COLOR"], !value.isEmpty {
            return false
        }
        if noColor {
            return false
        }
        if let value = environment["FORCE_COLOR"], !value.isEmpty, value != "0" {
            return true
        }
        return terminal && environment["TERM"] != "dumb"
    }

    static func wrap(_ text: String, width: Int) -> [String] {
        var result: [String] = []
        var line = ""
        for word in joiningCommands(tokens(text)) {
            if !line.isEmpty, line.count + 1 + word.count > width {
                result.append(line)
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty {
            result.append(line)
        }
        return result
    }

    /// Words, except that a `backticked` command is one token, so a wrap never
    /// splits a command someone will copy.
    private static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inCode = false
        for character in text {
            if character == "`" { inCode.toggle() }
            if character.isWhitespace, !inCode {
                if !current.isEmpty { result.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Joins a `curfew-ctl` command named in prose, such as "run curfew-ctl
    /// break-glass --help.", into one token: the program, its real subcommand
    /// names and any flags, up to the punctuation that ends the phrase.
    static func joiningCommands(_ words: [String]) -> [String] {
        var result: [String] = []
        var index = 0
        while index < words.count {
            var end = index
            if words[index] == "sudo", index + 1 < words.count, words[index + 1] == "curfew-ctl" {
                end += 1
            }
            guard words[end] == "curfew-ctl", !words[end].hasSuffix(".") else {
                result.append(words[index])
                index += 1
                continue
            }
            var command: any ParsableCommand.Type = CurfewCLI.self
            while end + 1 < words.count {
                let next = words[end + 1]
                let bare = next.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:)"))
                if bare.hasPrefix("-") {
                    end += 1
                } else if let sub = command.configuration.subcommands
                    .first(where: { $0._commandName == bare }) {
                    command = sub
                    end += 1
                } else {
                    break
                }
                if bare != next { break }
            }
            result.append(words[index ... end].joined(separator: " "))
            index = end + 1
        }
        return result
    }

    private static func pageResult(_ text: String, environment: [String: String]) throws {
        let words = try pagerWords(environment["PAGER"] ?? "/usr/bin/less -FRX")
        guard let command = words.first else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [command] + words.dropFirst()
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        do { try process.run() } catch {
            throw CLIError(
                "state.operation_failed",
                "Could not start the configured pager.",
                action: "Check PAGER or use --no-pager.",
                exitStatus: 1
            )
        }
        let previous = signal(SIGPIPE, SIG_IGN)
        defer { signal(SIGPIPE, previous) }
        do { try input.fileHandleForWriting.write(contentsOf: Data((text + "\n").utf8)) } catch {
            if (error as NSError).code != Int(EPIPE) {
                throw error
            }
        }
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CLIError(
                "state.operation_failed",
                "The configured pager stopped before completing.",
                action: "Check PAGER or use --no-pager.",
                exitStatus: 1
            )
        }
    }

    private static func pagerWords(_ value: String) throws -> [String] {
        var result: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        for character in value {
            if escaped {
                word.append(character); escaped = false; continue
            }
            if character == "\\", quote != "'" {
                escaped = true; continue
            }
            if let delimiter = quote {
                if character == delimiter {
                    quote = nil
                } else {
                    word.append(character)
                }
            } else if character == "'" || character == "\"" {
                quote = character
            } else if character.isWhitespace {
                if !word.isEmpty {
                    result.append(word); word = ""
                }
            } else {
                word.append(character)
            }
        }
        guard quote == nil, !escaped else {
            throw ValidationError("PAGER contains an unfinished quoted argument.")
        }
        if !word.isEmpty {
            result.append(word)
        }
        return result
    }
}
