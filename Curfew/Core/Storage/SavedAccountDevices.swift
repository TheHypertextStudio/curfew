import CurfewKit
import CurfewProtocols
import Foundation
import OSLog

private let savedDevicesLogger = Logger(
    subsystem: "studio.hypertext.curfew", category: "nearby-unlock"
)

/// The account's device list as the service last sent it, for checking a nearby
/// unlock while the service can't be reached. It holds public keys only.
///
/// A device removed from the account while this Mac is offline stays on the list
/// until the Mac reaches the service again, or until the list is too old to use.
struct SavedAccountDevices {
    private struct Saved: Codable {
        let deviceID: UUID
        let savedAt: Date
        let devices: [CurfewProtocols.AccountDeviceEnrollment]
    }

    static let maximumAge: TimeInterval = 7 * 24 * 60 * 60

    var url = SharedPaths.applicationSupport.appendingPathComponent("account-devices.json")

    /// `deviceID` is this Mac's own. Signing in to another account changes it, so a
    /// list from the account before never counts.
    func save(_ devices: [CurfewProtocols.AccountDeviceEnrollment], deviceID: UUID, at now: Date) {
        do {
            try JSONEncoder().encode(Saved(deviceID: deviceID, savedAt: now, devices: devices))
                .write(to: url, options: .atomic)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: url.path
            )
        } catch {
            savedDevicesLogger.error(
                "Could not save the device list: \(String(describing: error), privacy: .public)"
            )
        }
    }

    func load(deviceID: UUID, at now: Date) -> [CurfewProtocols.AccountDeviceEnrollment]? {
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.deviceID == deviceID,
              now.timeIntervalSince(saved.savedAt) <= Self.maximumAge
        else { return nil }
        return saved.devices
    }
}
