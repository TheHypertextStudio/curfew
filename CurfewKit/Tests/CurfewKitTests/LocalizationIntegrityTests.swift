@testable import CurfewKit
import Foundation
import Testing

struct LocalizationIntegrityTests {
    private static let repoRoot: URL = .init(fileURLWithPath: #filePath)
        .resolvingSymlinksInPath()
        .deletingLastPathComponent() // CurfewKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // CurfewKit
        .deletingLastPathComponent() // repo root

    private static let smokeLocales: [Locale] = [
        Locale(identifier: "en_US"),
        Locale(identifier: "en_GB"),
        Locale(identifier: "de_DE"),
        Locale(identifier: "ja_JP"),
        Locale(identifier: "ar_SA")
    ]

    @Test("CurfewKit ships a processable Localizable.xcstrings catalog")
    func curfewKitCatalogExistsAndIsValid() throws {
        let catalogURL = Self.repoRoot
            .appendingPathComponent("CurfewKit/Sources/CurfewKit/Resources/Localizable.xcstrings")
        try Self.validateCatalog(
            at: catalogURL,
            sourceDirectory: Self.repoRoot.appendingPathComponent("CurfewKit/Sources/CurfewKit"),
            requireReferencedKeys: true
        )
    }

    @Test("CurfewWidget ships a valid Localizable.xcstrings catalog")
    func curfewWidgetCatalogExistsAndIsValid() throws {
        let catalogURL = Self.repoRoot
            .appendingPathComponent("CurfewWidget/Resources/Localizable.xcstrings")
        try Self.validateCatalog(
            at: catalogURL,
            sourceDirectory: Self.repoRoot.appendingPathComponent("CurfewWidget"),
            requireReferencedKeys: true
        )
    }

    @Test("CurfewKit resolves strings from Bundle.module")
    func bundleModuleResolvesLocalizedStrings() throws {
        let bundleURL = try #require(
            Bundle.module.url(forResource: "Localizable", withExtension: "strings")
        )
        let strings = try #require(NSDictionary(contentsOf: bundleURL) as? [String: Any])
        #expect(!strings.isEmpty)
        #expect(CopyDeck.Phase.locked == "Locked")
        #expect(VoicePack.standard.lockedHeadline == "That's the day.")
    }

    @Test("CurfewScreenSaver defines CFBundleDevelopmentRegion and String Catalog settings")
    func screenSaverLocalizationMetadataConfigured() throws {
        let plistURL = Self.repoRoot.appendingPathComponent("CurfewScreenSaver/Info.plist")
        let plistData = try Data(contentsOf: plistURL)
        let plist = try #require(
            PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        #expect(plist["CFBundleDevelopmentRegion"] as? String == "$(DEVELOPMENT_LANGUAGE)")

        let pbxproj = try String(
            contentsOf: Self.repoRoot.appendingPathComponent("Curfew.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        let screenSaverSections = pbxproj.components(separatedBy: "CurfewScreenSaver/Info.plist;")
        // Debug and Release configurations both appear after Info.plist markers or inside their
        // blocks.
        let debugBlock = try #require(
            Self.buildConfigBlock(in: pbxproj, id: "CF5A0000000000000000000D")
        )
        let releaseBlock = try #require(
            Self.buildConfigBlock(in: pbxproj, id: "CF5A0000000000000000000E")
        )
        #expect(screenSaverSections.count == 3)
        for block in [debugBlock, releaseBlock] {
            #expect(block.contains("STRING_CATALOG_GENERATE_SYMBOLS = YES;"))
            #expect(block.contains("SWIFT_EMIT_LOC_STRINGS = YES;"))
        }
    }

    @Test("Weekday.localizedShortName adapts to locale while rawValue stays stable")
    func localizedWeekdayNamesAndStableRawValues() {
        let expectedRaw: [Weekday: Int] = [
            .sunday: 1, .monday: 2, .tuesday: 3, .wednesday: 4,
            .thursday: 5, .friday: 6, .saturday: 7
        ]
        for (day, raw) in expectedRaw {
            #expect(day.rawValue == raw)
        }
        let enMon = Weekday.monday.localizedShortName(in: Locale(identifier: "en_US"))
        let deMon = Weekday.monday.localizedShortName(in: Locale(identifier: "de_DE"))
        let jaMon = Weekday.monday.localizedShortName(in: Locale(identifier: "ja_JP"))
        let arMon = Weekday.monday.localizedShortName(in: Locale(identifier: "ar_SA"))
        #expect(enMon == "Mon")
        #expect(deMon != "Mon" && !deMon.isEmpty)
        #expect(jaMon != "Mon" && !jaMon.isEmpty)
        #expect(arMon != "Mon" && !arMon.isEmpty)
        // Machine token accessor remains strictly English.
        #expect(Weekday.monday.shortName == "Mon")
    }

    @Test("VoicePack and WeeklySchedule.reviewLines format cleanly across locales")
    func multiLocaleSmokeTest() throws {
        let sampleDate = Date(timeIntervalSince1970: 1_763_316_000) // 2025-11-16 18:00:00 UTC
        let utc = try #require(TimeZone(identifier: "UTC"))
        for locale in Self.smokeLocales {
            let voice = VoicePack.standard
            let until = voice.untilCurfew(sampleDate, locale: locale, timeZone: utc)
            let unlocks = voice.unlocksAt(sampleDate, locale: locale, timeZone: utc)
            let summary = voice.lockedSummary(until: sampleDate, locale: locale, timeZone: utc)
            let cooling = voice.overrideCoolingOff(seconds: 299, locale: locale)
            let oneMore = voice.moreTime(minutes: 1, locale: locale)
            let fiveMore = voice.moreTime(minutes: 5, locale: locale)
            for value in [until, unlocks, summary, cooling, oneMore, fiveMore] {
                #expect(!value.isEmpty, "Empty value for \(locale.identifier)")
            }

            let lines = WeeklySchedule.tenToSix.reviewLines(locale: locale)
            #expect(lines.count == 7)
            let expectedMon = Weekday.monday.localizedShortName(in: locale)
            // Foundation inserts Unicode bidi isolates around interpolated RTL runs.
            let strippedLine = lines[0]
                .replacingOccurrences(of: "\u{2068}", with: "")
                .replacingOccurrences(of: "\u{2069}", with: "")
            #expect(
                strippedLine.hasPrefix(expectedMon),
                "Expected \(lines[0]) to start with \(expectedMon) in \(locale.identifier)"
            )
            if locale.identifier == "de_DE" {
                #expect(lines[0].contains("22:00"))
            }
            if locale.identifier == "ja_JP" || locale.identifier == "ar_SA" {
                #expect(!lines[0].hasPrefix("Mon,"))
            }
        }
    }

    @Test("CopyDeck.weekSummary pluralizes through localization for 0, 1, and 2")
    func copyDeckWeekSummaryPlurals() {
        #expect(
            CopyDeck.weekSummary(daysHeld: 0, extensionsUsed: 1, overridesUsed: 0)
                == "0/7 days with lockout, 1 extension, 0 overrides this week."
        )
        #expect(
            CopyDeck.weekSummary(daysHeld: 3, extensionsUsed: 2, overridesUsed: 1)
                == "3/7 days with lockout, 2 extensions, 1 override this week."
        )
    }

    // MARK: - Catalog Validation Helpers

    private static func buildConfigBlock(in pbxproj: String, id: String) -> String? {
        guard let start = pbxproj.range(of: "\(id) /*"), let end = pbxproj.range(
            of: "};",
            range: start.upperBound ..< pbxproj.endIndex
        ) else {
            return nil
        }
        return String(pbxproj[start.lowerBound ..< end.upperBound])
    }

    private static func validateCatalog(
        at catalogURL: URL,
        sourceDirectory: URL,
        requireReferencedKeys: Bool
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

        let sources = requireReferencedKeys ? try swiftSourceContents(in: sourceDirectory) : ""

        let pluralExempt: Set = [
            "You can unlock in %d:%02d",
            "%lld of %lld characters",
            "%lld/7 days with lockout, %@, %@ this week."
        ]
        let integerPlaceholderRegex = try NSRegularExpression(
            pattern: #"%(?:\d+\$)?(?:ll|l|h|hh)?[diu]"#
        )

        for (key, rawEntry) in strings {
            guard let entry = rawEntry as? [String: Any] else { continue }
            let extractionState = entry["extractionState"] as? String
            #expect(
                extractionState != "stale",
                "Stale key '\(key)' in \(catalogURL.lastPathComponent)"
            )
            if requireReferencedKeys {
                // Allow quoted key literal or prefix up to first placeholder for interpolated keys.
                let needle = firstStaticFragment(of: key)
                if !needle.isEmpty {
                    #expect(
                        sources.contains(needle),
                        "Key '\(key)' not referenced under \(sourceDirectory.lastPathComponent)"
                    )
                }
            }
            let range = NSRange(key.startIndex ..< key.endIndex, in: key)
            let hasIntPlaceholder = integerPlaceholderRegex.firstMatch(in: key, range: range) != nil
            if hasIntPlaceholder, !pluralExempt.contains(key) {
                let localizations = entry["localizations"] as? [String: Any]
                let english = localizations?["en"] as? [String: Any]
                let variations = english?["variations"] as? [String: Any]
                let plural = variations?["plural"] as? [String: Any]
                let message = "Key '\(key)' in \(catalogURL.lastPathComponent) lacks plural variations"
                #expect(plural?["one"] != nil && plural?["other"] != nil, "\(message)")
            }
        }
    }

    private static func firstStaticFragment(of key: String) -> String {
        guard let percent = key.range(of: "%") else { return key }
        return String(key[key.startIndex ..< percent.lowerBound])
    }

    private static func swiftSourceContents(in directory: URL) throws -> String {
        let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: nil
        )
        var chunks: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let raw = try String(contentsOf: url, encoding: .utf8)
            let joined = raw.replacingOccurrences(of: "\\\n", with: "")
                .replacingOccurrences(of: #"\u{201C}"#, with: "\u{201C}")
                .replacingOccurrences(of: #"\u{201D}"#, with: "\u{201D}")
            let collapsed = joined.replacingOccurrences(
                of: #"\s+"#,
                with: " ",
                options: .regularExpression
            )
            chunks.append(collapsed)
        }
        return chunks.joined(separator: "\n")
    }
}
