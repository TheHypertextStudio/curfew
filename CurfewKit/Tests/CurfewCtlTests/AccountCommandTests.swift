@testable import curfew_ctl
import CurfewKit
import Foundation
import Testing

struct AccountCommandTests {
    @Test("Account status reports an account-free Mac")
    func accountFree() throws {
        let object = try AccountStatusCommand.object(settings: .default)
        #expect(object["enrolled"] as? Bool == false)
        #expect(object["device_id"] == nil)
        #expect(AccountStatusCommand.formatPlain(settings: .default)
            .contains("Not connected to a Curfew account."))
    }

    @Test("Account status reports the enrolled device and morning release policy")
    func enrolled() throws {
        var settings = CurfewSettings.default
        let device = UUID()
        settings.accountSync = AccountSyncConfiguration(
            enrollment: AccountDeviceEnrollment(
                deviceID: device, keyEpoch: 3,
                enrolledAt: Date(timeIntervalSince1970: 1_800_000_000)
            ),
            releasePolicy: nil
        )
        let object = try AccountStatusCommand.object(settings: settings)
        #expect(object["enrolled"] as? Bool == true)
        #expect(object["device_id"] as? String == device.uuidString)
        #expect(object["key_epoch"] as? Int == 3)
        #expect(object["enrolled_at"] as? String == "2027-01-15T08:00:00Z")
        #expect(object["morning_release"] as? String == "schedule")
        let text = AccountStatusCommand.formatPlain(settings: settings)
        #expect(text.contains("Connected"))
        #expect(text.contains(device.uuidString))
    }

    private func withBundle(_ body: (URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appendingPathComponent("Curfew.app/Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        for directory in [macOS, resources] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleExecutable": "Curfew", "CFBundleIdentifier": "test"],
            format: .xml, options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let app = macOS.appendingPathComponent("Curfew")
        try Data().write(to: app)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
        try body(resources.appendingPathComponent("curfew-ctl"), app)
    }

    @Test("Account enrollment runs the app bundled with this command")
    func enrollDelegatesToBundledApp() throws {
        try withBundle { cli, app in
            #expect(try AccountEnrollCommand.appExecutable(forCLI: cli).path == app.path)
            var launched: [String] = []
            let command = try AccountEnrollCommand.parse([])
            let status = try command.enroll(cli: cli, interactive: true) { url, arguments in
                launched = [url.path] + arguments
                return 0
            }
            #expect(status == 0)
            #expect(launched == [app.path, "--ssh-enroll"])
        }
    }

    @Test("Account enrollment previews, refuses scripts, and needs the bundled app")
    func enrollGuards() throws {
        try withBundle { cli, app in
            var calls = 0
            let preview = try AccountEnrollCommand.parse(["--dry-run"])
            #expect(try preview.enroll(cli: cli, interactive: false) { _, _ in
                calls += 1
                return 0
            } == nil)
            #expect(try preview.plan(cli: cli) == "Would run \(app.path) --ssh-enroll.")
            let unattended = try AccountEnrollCommand.parse([])
            #expect(throws: CLIError.self) {
                _ = try unattended.enroll(cli: cli, interactive: false) { _, _ in
                    calls += 1
                    return 0
                }
            }
            #expect(calls == 0)
        }
        let loose = URL(fileURLWithPath: "/usr/local/bin/curfew-ctl")
        #expect(throws: CLIError.self) { _ = try AccountEnrollCommand.appExecutable(forCLI: loose) }
    }
}
