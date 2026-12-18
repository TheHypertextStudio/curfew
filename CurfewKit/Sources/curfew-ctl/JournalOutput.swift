import CurfewKit
import Foundation

/// Renders Journal days for the terminal, scripts, and spreadsheets.
enum JournalOutput {
    static let csvHeader = "date,ending_cause,stopped_at,scheduled_curfew,stop_offset_minutes," +
        "extension_count,extension_minutes,override_count,override_minutes," +
        "one_thing,one_thing_done,readiness,evening_rating"

    static func object(_ records: [JournalDayRecord], calendar: Calendar) throws -> [String: Any] {
        try ["days": records.map { try dayObject($0, calendar: calendar) }]
    }

    static func csv(_ records: [JournalDayRecord], calendar: Calendar) -> String {
        let rows = records.map { csvFields($0, calendar: calendar).joined(separator: ",") }
        return ([csvHeader] + rows).joined(separator: "\r\n")
    }

    private static func csvFields(_ record: JournalDayRecord, calendar: Calendar) -> [String] {
        let iso = ISO8601DateFormatter()
        var fields: [String] = [dayString(record.day, calendar: calendar)]
        fields.append(record.ending?.cause.rawValue ?? "")
        fields.append(record.stoppedAt.map { iso.string(from: $0) } ?? "")
        fields.append(record.scheduledCurfew.map { iso.string(from: $0) } ?? "")
        fields.append(record.stopOffsetMinutes.map { String($0) } ?? "")
        fields += [record.extensionCount, record.extensionMinutes].map { String($0) }
        fields += [record.overrideCount, record.overrideMinutes].map { String($0) }
        fields.append(record.oneThing.map { quoted($0) } ?? "")
        fields.append(record.oneThingDone.map { String($0) } ?? "")
        fields.append(record.readiness.map { ratingText($0) } ?? "")
        fields.append(record.eveningRating.map { ratingText($0) } ?? "")
        return fields
    }

    static func plain(_ records: [JournalDayRecord], calendar: Calendar) -> String {
        guard !records.isEmpty else { return "No journal days in this range." }
        var heading = Date.FormatStyle(calendar: calendar).weekday(.abbreviated).month(.abbreviated)
            .day().year()
        heading.timeZone = calendar.timeZone
        return records.map { record in
            var lines = [heading.format(record.day)]
            if let line = stopLine(record) {
                lines.append("  \(line)")
            }
            if let oneThing = record.oneThing {
                let answer = record.oneThingDone.map { $0 ? " (done)" : " (not done)" } ?? ""
                lines.append("  One thing: \(oneThing)\(answer)")
            }
            if let extra = extraTimeLine(record) {
                lines.append("  Extra time: \(extra)")
            }
            lines += record.overrideReasons.map { "  Override reason: \($0)" }
            if let readiness = record.readiness {
                lines.append("  Readiness: \(ratingText(readiness))")
            }
            if let rating = record.eveningRating {
                lines.append("  Evening: \(ratingText(rating))")
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func dayObject(
        _ record: JournalDayRecord, calendar: Calendar
    ) throws -> [String: Any] {
        let iso = ISO8601DateFormatter()
        var object: [String: Any] = try [
            "date": dayString(record.day, calendar: calendar),
            "extension_count": record.extensionCount,
            "extension_seconds": CLIOutput.durationSeconds(record.extensionMinutes),
            "override_count": record.overrideCount,
            "override_seconds": CLIOutput.durationSeconds(record.overrideMinutes),
            "override_reasons": record.overrideReasons,
            "evening_answers": record.eveningAnswers.map { answer in
                ["prompt": answer.promptTextSnapshot, "value": valueObject(answer.value)]
            }
        ]
        if let ending = record.ending {
            object["ending"] = [
                "cause": ending.cause.rawValue,
                "stopped_at": iso.string(from: ending.stoppedAt),
                "scheduled_curfew": iso.string(from: ending.scheduledCurfew)
            ]
        }
        if let offset = record.stopOffsetMinutes {
            object["stop_offset_seconds"] = try CLIOutput.durationSeconds(offset)
        }
        if let outcome = record.outcome {
            object["outcome"] = outcomeName(outcome)
        }
        if let oneThing = record.oneThing {
            var value: [String: Any] = ["text": oneThing]
            if let done = record.oneThingDone {
                value["done"] = done
            }
            object["one_thing"] = value
        }
        if let readiness = record.readiness {
            object["readiness"] = ["value": readiness.value, "scale": readiness.scale]
        }
        if let rating = record.eveningRating {
            object["evening_rating"] = ["value": rating.value, "scale": rating.scale]
        }
        return object
    }

    private static func stopLine(_ record: JournalDayRecord) -> String? {
        guard let offset = record.stopOffsetMinutes, let ending = record.ending else { return nil }
        let when = switch offset {
        case ..<0: "Stopped \(-offset) min before curfew"
        case 0: "Stopped at curfew"
        default: "Stopped \(offset) min after curfew"
        }
        let cause = switch ending.cause {
        case .calledItADay: "called it a day"
        case .lock: "the lock ended it"
        }
        return "\(when) (\(cause))"
    }

    private static func extraTimeLine(_ record: JournalDayRecord) -> String? {
        let parts = [
            grantText(record.extensionCount, "extension", minutes: record.extensionMinutes),
            grantText(record.overrideCount, "override", minutes: record.overrideMinutes)
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func grantText(_ count: Int, _ noun: String, minutes: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(count) \(noun)\(count == 1 ? "" : "s") (\(minutes) min)"
    }

    private static func outcomeName(_ outcome: JournalDayOutcome) -> String {
        switch outcome {
        case .stoppedBeforeCurfew: "stopped_before_curfew"
        case .endedByLock: "ended_by_lock"
        case .ranOver: "ran_over"
        }
    }

    private static func valueObject(_ value: ReflectionValue) -> Any {
        switch value {
        case .text(let text): text
        case .rating(let rating, let scale): ["value": rating, "scale": scale]
        case .mood(let mood): mood.rawValue
        }
    }

    private static func ratingText(_ rating: JournalRating) -> String {
        "\(rating.value)/\(rating.scale)"
    }

    private static func quoted(_ text: String) -> String {
        "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func dayString(_ day: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: day)
    }
}
