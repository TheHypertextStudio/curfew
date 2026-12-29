import Foundation
import XCTest

/// Verifies that both the app bundle and the embedded widget extension carry
/// valid Apple privacy manifests declaring every Required Reason API used at
/// runtime.
final class PrivacyManifestTests: XCTestCase {
    private struct Manifest: Decodable {
        struct AccessedAPIType: Decodable, Equatable {
            let category: String
            let reasons: [String]

            enum CodingKeys: String, CodingKey {
                case category = "NSPrivacyAccessedAPIType"
                case reasons = "NSPrivacyAccessedAPITypeReasons"
            }
        }

        let tracking: Bool
        let trackingDomains: [String]
        let collectedDataTypes: [[String: String]]
        let accessedAPITypes: [AccessedAPIType]

        enum CodingKeys: String, CodingKey {
            case tracking = "NSPrivacyTracking"
            case trackingDomains = "NSPrivacyTrackingDomains"
            case collectedDataTypes = "NSPrivacyCollectedDataTypes"
            case accessedAPITypes = "NSPrivacyAccessedAPITypes"
        }
    }

    func testAppPrivacyManifestDeclaresRequiredReasonAPIs() throws {
        let manifest = try loadManifest(from: Bundle.main, label: "Curfew.app")
        XCTAssertFalse(manifest.tracking)
        XCTAssertTrue(manifest.trackingDomains.isEmpty)
        XCTAssertTrue(manifest.collectedDataTypes.isEmpty)
        assertManifest(
            manifest,
            declares: [
                "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1", "1C8F.1"],
                "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1"],
                "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"]
            ]
        )
    }

    func testWidgetPrivacyManifestDeclaresRequiredReasonAPIs() throws {
        let pluginsURL = try XCTUnwrap(
            Bundle.main.builtInPlugInsURL,
            "Expected Curfew.app to expose its PlugIns directory."
        )
        let widgetURL = pluginsURL.appendingPathComponent("CurfewWidget.appex")
        let widgetBundle = try XCTUnwrap(
            Bundle(url: widgetURL),
            "Expected CurfewWidget.appex at \(widgetURL.path)."
        )
        let manifest = try loadManifest(from: widgetBundle, label: "CurfewWidget.appex")
        XCTAssertFalse(manifest.tracking)
        XCTAssertTrue(manifest.trackingDomains.isEmpty)
        XCTAssertTrue(manifest.collectedDataTypes.isEmpty)
        assertManifest(
            manifest,
            declares: [
                "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1", "1C8F.1"],
                "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1"]
            ]
        )
    }

    private func loadManifest(from bundle: Bundle, label: String) throws -> Manifest {
        let url = try XCTUnwrap(
            bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
            "Expected PrivacyInfo.xcprivacy inside \(label)."
        )
        let data = try Data(contentsOf: url)
        return try PropertyListDecoder().decode(Manifest.self, from: data)
    }

    private func assertManifest(
        _ manifest: Manifest,
        declares expected: [String: [String]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let actual = Dictionary(
            uniqueKeysWithValues: manifest.accessedAPITypes.map { entry in
                (entry.category, Set(entry.reasons))
            }
        )
        let expectedSets = expected.mapValues(Set.init)
        XCTAssertEqual(actual, expectedSets, file: file, line: line)
    }
}
