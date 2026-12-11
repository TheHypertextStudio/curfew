import Foundation

/// Pure serialisers that turn a list of ``Reflection`` into an exportable
/// document. Kept in CurfewKit (no UI/Foundation-UI dependency) so the app's
/// export menu, and any future CLI export, share one implementation and so the
/// formats are unit-testable.
public enum ReflectionExport {
    /// A human-readable Markdown journal: an `# Reflections` title, one `##`
    /// section per day (ascending), and `### Sunrise / ### Evening` blocks whose
    /// answers render as `**prompt**` with the value beneath (text) or inline
    /// (rating `n/max`, mood label). Empty input yields a title-only document so
    /// callers always get well-formed output.
    public static func markdown(
        _ reflections: [Reflection],
        calendar: Calendar = .current
    ) -> String {
        var dayStyle = Date.FormatStyle(calendar: calendar)
            .weekday(.wide)
            .month(.wide)
            .day()
            .year()
        dayStyle.timeZone = calendar.timeZone
        var timeStyle = Date.FormatStyle(
            date: .omitted,
            time: .shortened,
            calendar: calendar
        )
        timeStyle.timeZone = calendar.timeZone

        var lines = ["# Reflections", ""]
        let sorted = reflections.sorted { $0.timestamp < $1.timestamp }
        let byDay = Dictionary(grouping: sorted) { calendar.startOfDay(for: $0.timestamp) }

        for day in byDay.keys.sorted() {
            lines.append("## \(dayStyle.format(day))")
            lines.append("")
            for reflection in byDay[day] ?? [] {
                lines.append(
                    "### \(reflection.gate.displayName) · \(timeStyle.format(reflection.timestamp))"
                )
                for answer in reflection.answers {
                    switch answer.value {
                    case .text(let prose):
                        lines.append("- **\(answer.promptTextSnapshot)**")
                        lines.append("  \(prose)")
                    default:
                        lines.append(
                            "- **\(answer.promptTextSnapshot)** "
                                + reflectionValueText(answer.value)
                        )
                    }
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Structured JSON matching the `curfew_get_reflections` MCP shape:
    /// `{ "reflections": [ { timestamp, gate, answers: [...] } ] }`. Pretty-
    /// printed and sorted-key for stable diffs. Reuses ``reflectionAnswerJSON``.
    public static func json(_ reflections: [Reflection]) -> String {
        let items: [[String: Any]] = reflections
            .sorted { $0.timestamp < $1.timestamp }
            .map { reflection in
                [
                    "timestamp": reflection.timestamp.ISO8601Format(),
                    "gate": reflection.gate.rawValue,
                    "answers": reflection.answers.map(reflectionAnswerJSON)
                ]
            }
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: ["reflections": items],
                options: [.prettyPrinted, .sortedKeys]
            ),
            let text = String(data: data, encoding: .utf8)
        else {
            return "{\"reflections\":[]}"
        }
        return text
    }
}
