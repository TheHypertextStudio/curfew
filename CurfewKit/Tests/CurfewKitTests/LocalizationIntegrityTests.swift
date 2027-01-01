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
        try CatalogValidator.validate(
            at: catalogURL,
            sourceDirectory: Self.repoRoot.appendingPathComponent("CurfewKit/Sources/CurfewKit"),
            requireReferencedKeys: true
        )
    }

    @Test("CurfewWidget ships a valid Localizable.xcstrings catalog")
    func curfewWidgetCatalogExistsAndIsValid() throws {
        let catalogURL = Self.repoRoot
            .appendingPathComponent("CurfewWidget/Resources/Localizable.xcstrings")
        try CatalogValidator.validate(
            at: catalogURL,
            sourceDirectory: Self.repoRoot.appendingPathComponent("CurfewWidget"),
            requireReferencedKeys: true
        )
    }

    @Test("Curfew app ships clean Localizable, InfoPlist, and AppShortcuts catalogs")
    func curfewAppCatalogsExistAndAreValid() throws {
        let appLocalizable = Self.repoRoot
            .appendingPathComponent("Curfew/Resources/Localizable.xcstrings")
        try CatalogValidator.validate(
            at: appLocalizable,
            sourceDirectory: Self.repoRoot.appendingPathComponent("Curfew"),
            requireReferencedKeys: false,
            rejectManualState: true
        )

        let infoPlist = Self.repoRoot
            .appendingPathComponent("Curfew/Resources/InfoPlist.xcstrings")
        try CatalogValidator.validate(
            at: infoPlist,
            sourceDirectory: Self.repoRoot.appendingPathComponent("Curfew"),
            requireReferencedKeys: false,
            rejectManualState: true
        )
        let infoData = try Data(contentsOf: infoPlist)
        let infoRoot = try #require(
            JSONSerialization.jsonObject(with: infoData) as? [String: Any]
        )
        let infoStrings = try #require(infoRoot["strings"] as? [String: Any])
        for requiredKey in [
            "CFBundleDisplayName",
            "NSAccessibilityUsageDescription",
            "NSAppleEventsUsageDescription",
            "NSCalendarsFullAccessUsageDescription",
            "NSCalendarsUsageDescription",
            "NSCameraUsageDescription",
            "NSLocalNetworkUsageDescription"
        ] {
            #expect(
                infoStrings[requiredKey] != nil,
                "Missing \(requiredKey) in InfoPlist.xcstrings"
            )
        }

        let appShortcuts = Self.repoRoot
            .appendingPathComponent("Curfew/Resources/AppShortcuts.xcstrings")
        try CatalogValidator.validate(
            at: appShortcuts,
            sourceDirectory: Self.repoRoot.appendingPathComponent("Curfew/App/Intents"),
            requireReferencedKeys: false,
            rejectManualState: true
        )
        let shortcutsData = try Data(contentsOf: appShortcuts)
        let shortcutsRoot = try #require(
            JSONSerialization.jsonObject(with: shortcutsData) as? [String: Any]
        )
        let shortcutsStrings = try #require(shortcutsRoot["strings"] as? [String: Any])
        #expect(shortcutsStrings.keys.contains { $0.contains("${applicationName}") })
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
            CatalogValidator.buildConfigBlock(in: pbxproj, id: "CF5A0000000000000000000D")
        )
        let releaseBlock = try #require(
            CatalogValidator.buildConfigBlock(in: pbxproj, id: "CF5A0000000000000000000E")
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
}
