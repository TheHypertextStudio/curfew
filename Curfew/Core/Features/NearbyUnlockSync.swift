import CurfewKit
import CurfewProtocols
import Foundation

/// What account sync keeps for sharing morning unlocks over the local network.
@MainActor
final class NearbyUnlockSync {
    let link: NearbyUnlockLink
    let savedDevices: SavedAccountDevices
    private let defaults: UserDefaults
    private var lastStartAttempt: Date?

    private static let askedKey = "nearbyUnlockAskedForAccess"
    private static let startRetryInterval: TimeInterval = 60

    init(
        link: NearbyUnlockLink? = nil,
        savedDevices: SavedAccountDevices? = nil,
        defaults: UserDefaults = UserDefaults(suiteName: SharedPaths.defaultsSuiteName)
            ?? .standard
    ) {
        self.link = link ?? NearbyUnlockLink()
        self.savedDevices = savedDevices ?? SavedAccountDevices()
        self.defaults = defaults
    }

    /// `nil` in test hosts and demos, which must not use the local network or make
    /// macOS ask for it.
    static func forThisProcess() -> NearbyUnlockSync? {
        guard !RuntimeEnvironment.isUnitTestHost, !RuntimeEnvironment.isDemoFixture
        else { return nil }
        return NearbyUnlockSync()
    }

    /// The first use makes macOS ask for access, and nobody can answer that behind
    /// the lock or the morning screen. Later uses never ask.
    func canStart(mayAskForAccess: Bool, at now: Date) -> Bool {
        guard mayAskForAccess || defaults.bool(forKey: Self.askedKey) else { return false }
        if let lastStartAttempt,
           abs(now.timeIntervalSince(lastStartAttempt)) < Self.startRetryInterval {
            return false
        }
        lastStartAttempt = now
        return true
    }

    func start(accountRootKey: Data, onRecord: @escaping (Data) -> Void) {
        defaults.set(true, forKey: Self.askedKey)
        link.start(accountRootKey: accountRootKey, onRecord: onRecord)
    }

    func stop() {
        link.stop()
        lastStartAttempt = nil
    }
}

/// A morning unlock heard over the local network counts by the same rules as one
/// from the account service, so it works while the internet is down.
@MainActor
extension NativeAccountSyncTransport {
    /// How long the service gets to send the current device list.
    private static let deviceListTimeout: Duration = .seconds(4)

    func updateNearbyUnlock(
        _ schedule: NearbyUnlockSchedule, mayAskForAccess: Bool, deviceID: UUID
    ) -> Bool {
        guard let nearby else { return false }
        if !nearby.link.isRunning {
            guard nearby.canStart(mayAskForAccess: mayAskForAccess, at: now()),
                  let keys = try? keyStore.load(deviceID: deviceID)
            else { return false }
            let generation = connectionGeneration
            nearby.start(accountRootKey: keys.accountRootKey) { [weak self] record in
                Task { [weak self] in
                    await self?.receiveNearbyRecord(
                        record, deviceID: deviceID, generation: generation
                    )
                }
            }
        }
        nearby.link.schedule = schedule
        return nearby.link.isBlocked
    }

    func receiveNearbyRecord(_ data: Data, deviceID: UUID, generation: Int) async {
        guard isCurrentConnection(generation),
              let record = try? JSONDecoder().decode(
                  CurfewProtocols.EncryptedRecord.self, from: data
              ),
              record.namespace == .campaigns,
              record.writerDeviceID != deviceID.uuidString.lowercased(),
              let keys = try? keyStore.load(deviceID: deviceID),
              let peers = await devicesForNearbyUnlock(deviceID: deviceID, generation: generation),
              isCurrentConnection(generation)
        else { return }
        reportMorningReleases(
            in: [record], peers: peers, deviceID: deviceID, accountRootKey: keys.accountRootKey
        )
    }

    /// The service's list when it answers, so a removed device stops counting at
    /// once. The saved list is only for when the service can't be reached, and
    /// never for when it refuses this Mac.
    private func devicesForNearbyUnlock(
        deviceID: UUID, generation: Int
    ) async -> [CurfewProtocols.AccountDeviceEnrollment]? {
        let request = Task {
            try await enrolledDevices(deviceID: deviceID, generation: generation)
        }
        let timeout = Task {
            try await Task.sleep(for: Self.deviceListTimeout)
            request.cancel()
        }
        defer { timeout.cancel() }
        do {
            return try await request.value
        } catch is URLError {
            return nearby?.savedDevices.load(deviceID: deviceID, at: now())
        } catch is CancellationError {
            return nearby?.savedDevices.load(deviceID: deviceID, at: now())
        } catch {
            return nil
        }
    }
}
