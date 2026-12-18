import ArgumentParser
import Foundation

enum CLISuggestions {
    static func closest(_ input: String, in candidates: [String]) -> String? {
        guard !input.isEmpty, input.count <= 128 else { return nil }
        let limit = max(1, min(3, input.count / 3))
        return candidates.sorted().map { ($0, distance(input, $0)) }
            .filter { $0.1 <= limit }.min { $0.1 < $1.1 }?.0
    }

    static func parserAction(for message: String) -> String? {
        guard message.hasPrefix("Unexpected argument '"),
              let input = message.split(separator: "'").dropFirst().first,
              let suggestion = closest(String(input), in: commandNames(CurfewCLI.self)) else {
            return nil
        }
        return "Did you mean '\(suggestion)'?"
    }

    private static func commandNames(_ command: any ParsableCommand.Type) -> [String] {
        command.configuration.subcommands.flatMap { [$0._commandName] + commandNames($0) }
    }

    /// Edit distance that counts swapping two neighboring letters as one
    /// edit, since that is the most common typo ("stauts" for "status").
    private static func distance(_ first: String, _ second: String) -> Int {
        let left = Array(first)
        let right = Array(second)
        var table = Array(
            repeating: Array(repeating: 0, count: right.count + 1),
            count: left.count + 1
        )
        for row in 0 ... left.count { table[row][0] = row }
        for column in 0 ... right.count { table[0][column] = column }
        for row in stride(from: 1, through: left.count, by: 1) {
            for column in stride(from: 1, through: right.count, by: 1) {
                let cost = left[row - 1] == right[column - 1] ? 0 : 1
                table[row][column] = min(
                    table[row - 1][column] + 1,
                    table[row][column - 1] + 1,
                    table[row - 1][column - 1] + cost
                )
                if row > 1, column > 1, left[row - 1] == right[column - 2],
                   left[row - 2] == right[column - 1] {
                    table[row][column] = min(table[row][column], table[row - 2][column - 2] + 1)
                }
            }
        }
        return table[left.count][right.count]
    }
}
