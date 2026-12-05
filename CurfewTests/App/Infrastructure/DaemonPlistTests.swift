@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct DaemonPlistTests {
    @Test("Production and development helpers have isolated identities and paths")
    func helperPlistsAreFlavorSpecific() throws {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Curfew/Resources/LaunchDaemons")

        for flavor in CurfewFlavor.allCases {
            let plistURL = resources.appendingPathComponent(flavor.daemonPlistName)
            let data = try Data(contentsOf: plistURL)
            let plist = try #require(
                PropertyListSerialization.propertyList(
                    from: data,
                    options: [],
                    format: nil
                ) as? [String: Any]
            )

            #expect(plist["Label"] as? String == flavor.daemonLabel)
            #expect(plist["BundleProgram"] as? String == "Contents/Resources/curfew-daemon")
            #expect(plist["ProgramArguments"] == nil)
            let environment = try #require(plist["EnvironmentVariables"] as? [String: String])
            #expect(environment["CURFEW_FLAVOR"] == flavor.environmentValue)

            // A condition on a file nobody writes looks like a restart rule and
            // never fires, so the interval is the only one.
            #expect(plist["KeepAlive"] == nil)
            #expect(plist["RunAtLoad"] as? Bool == true)
            #expect(plist["StartInterval"] as? Int == 15)
        }
    }
}
