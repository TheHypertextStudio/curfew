import Foundation
import Testing

enum CatalogValidator {
    private static let pluralExempt: Set = [
        "You can unlock in %d:%02d",
        "%lld of %lld characters",
        "%lld/7 days with lockout, %@, %@ this week.",
        "Could not cancel a pending shutdown: /usr/bin/pkill exited with status %d.",
        "Could not cancel a pending shutdown: /usr/bin/pkill was terminated by signal %d.",
        "%lld:%02d",
        "Additional delay: %lld min",
        "Delay shutdown for at most: %lld min",
        "%lld min",
        "A time card needs %lld working days. This year has %lld.",
        "%lld of %lld minutes tracked.",
        "%lld%%"
    ]

    static func buildConfigBlock(in pbxproj: String, id: String) -> String? {
        guard let start = pbxproj.range(of: "\(id) /*"), let end = pbxproj.range(
            of: "};",
            range: start.upperBound ..< pbxproj.endIndex
        ) else {
            return nil
        }
        return String(pbxproj[start.lowerBound ..< end.upperBound])
    }

    static func validate(
        at catalogURL: URL,
        sourceDirectory: URL,
        requireReferencedKeys: Bool,
        rejectManualState: Bool = false
    ) throws {
        let data = try Data(contentsOf: catalogURL)
        let root = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any],
            "Invalid JSON in \(catalogURL.lastPathComponent)"
        )
        #expect(root["sourceLanguage"] as? String == "en")
        let strings = try #require(root["strings"] as? [String: Any])
        #expect(!strings.isEmpty, "Catalog \(catalogURL.lastPathComponent) must not be empty")
        #expect(strings[""] == nil, "Catalog \(catalogURL.lastPathComponent) has empty seed key")

        let context = try ValidationContext(
            catalogName: catalogURL.lastPathComponent,
            sources: requireReferencedKeys ? swiftSourceContents(in: sourceDirectory) : "",
            sourceName: sourceDirectory.lastPathComponent,
            requireReferencedKeys: requireReferencedKeys,
            rejectManualState: rejectManualState,
            integerRegex: NSRegularExpression(pattern: #"%(\d+\$)?(?:ll|l|h|hh)?[diu]"#)
        )
        for (key, rawEntry) in strings {
            guard let entry = rawEntry as? [String: Any] else { continue }
            validateEntry(key: key, entry: entry, context: context)
        }
    }

    private struct ValidationContext {
        let catalogName: String
        let sources: String
        let sourceName: String
        let requireReferencedKeys: Bool
        let rejectManualState: Bool
        let integerRegex: NSRegularExpression
    }

    private static func validateEntry(
        key: String,
        entry: [String: Any],
        context: ValidationContext
    ) {
        let extractionState = entry["extractionState"] as? String
        #expect(extractionState != "stale", "Stale key '\(key)' in \(context.catalogName)")
        if context.rejectManualState {
            #expect(
                extractionState != "manual",
                "Legacy manual key '\(key)' in \(context.catalogName)"
            )
        }
        if context.requireReferencedKeys {
            let needle = firstStaticFragment(of: key)
            if !needle.isEmpty {
                #expect(
                    context.sources.contains(needle),
                    "Key '\(key)' not referenced under \(context.sourceName)"
                )
            }
        }
        let range = NSRange(key.startIndex ..< key.endIndex, in: key)
        if context.integerRegex.firstMatch(in: key, range: range) != nil,
           !pluralExempt.contains(key) {
            let english = (entry["localizations"] as? [String: Any])?["en"] as? [String: Any]
            let plural = (english?["variations"] as? [String: Any])?["plural"] as? [String: Any]
            let message = "Key '\(key)' in \(context.catalogName) lacks plural variations"
            #expect(plural?["one"] != nil && plural?["other"] != nil, "\(message)")
        }
    }

    private static func firstStaticFragment(of key: String) -> String {
        guard let percent = key.range(of: "%") else { return key }
        return String(key[key.startIndex ..< percent.lowerBound])
    }

    private static func swiftSourceContents(in directory: URL) throws -> String {
        let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil
        )
        var chunks: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let raw = try String(contentsOf: url, encoding: .utf8)
            let joined = raw.replacingOccurrences(of: "\\\n", with: "")
                .replacingOccurrences(of: #"\u{201C}"#, with: "\u{201C}")
                .replacingOccurrences(of: #"\u{201D}"#, with: "\u{201D}")
            chunks.append(joined.replacingOccurrences(
                of: #"\s+"#, with: " ", options: .regularExpression
            ))
        }
        return chunks.joined(separator: "\n")
    }
}
