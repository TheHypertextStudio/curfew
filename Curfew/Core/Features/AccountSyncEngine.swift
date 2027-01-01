import CurfewKit
import Foundation
import Observation

/// Transport boundary for the account coordinator. The production WebSocket
/// adapter can be attached without teaching the app model about routing or
/// sending decrypted settings across a process boundary.
@MainActor
protocol AccountSyncTransporting: AnyObject {
    func connect(deviceID: UUID, callbacks: AccountSyncTransportCallbacks)
    func publishDeviceStatus(_ report: DeviceStatusReport, deviceID: UUID)
    func publishLocalSchedule(
        _ schedule: WeeklySchedule,
        enrollment: AccountDeviceEnrollment
    )
    func publishReflections(_ reflections: [Reflection], enrollment: AccountDeviceEnrollment)
    func publishUnlocks(_ unlocks: [EarlyUnlock], enrollment: AccountDeviceEnrollment)
    func publishMorningRelease(_ release: MorningRelease, enrollment: AccountDeviceEnrollment)
    /// Returns whether macOS blocks Curfew on the local network.
    func updateNearbyUnlock(
        _ schedule: NearbyUnlockSchedule, mayAskForAccess: Bool, deviceID: UUID
    ) -> Bool
    func disconnect()
    func disconnectAndWaitForPendingOperations() async
}

extension AccountSyncTransporting {
    func publishLocalSchedule(
        _: WeeklySchedule,
        enrollment _: AccountDeviceEnrollment
    ) {}

    func publishReflections(_: [Reflection], enrollment _: AccountDeviceEnrollment) {}

    func publishUnlocks(_: [EarlyUnlock], enrollment _: AccountDeviceEnrollment) {}

    func publishMorningRelease(_: MorningRelease, enrollment _: AccountDeviceEnrollment) {}

    func updateNearbyUnlock(
        _: NearbyUnlockSchedule, mayAskForAccess _: Bool, deviceID _: UUID
    ) -> Bool {
        false
    }

    func disconnectAndWaitForPendingOperations() async {
        disconnect()
    }
}

struct AccountSyncTransportCallbacks {
    let onSynchronized: (Date) -> Void
    let onOffline: () -> Void
    let onWakeStatus: (AccountWakeStatusUpdate) -> Void
    let onRemoteOverride: (AccountRemoteOverride?) -> Void
    let onRemoteCommandResult: (RemoteCommandResult) -> Void
    let onFailure: (String) -> Void
    /// A verified, decrypted, and validated account schedule.
    var onRemoteSchedule: (WeeklySchedule) -> Void = { _ in }
    /// The checkpoint entries the account holds, reported after every read.
    var onCheckpointSnapshot: (AccountCheckpointSnapshot) -> Void = { _ in }
    /// The early unlocks the account holds, reported after every read.
    var onUnlockSnapshot: (AccountUnlockSnapshot) -> Void = { _ in }
    /// Verified morning unlocks from the person's other devices.
    var onMorningReleases: ([MorningRelease]) -> Void = { _ in }
    /// Every account settings record was read and accepted.
    var onEncryptedSettingsRead: (Date) -> Void = { _ in }
    /// All queued local account settings records were accepted by the coordinator.
    var onEncryptedSettingsPublished: (Date) -> Void = { _ in }
    /// A signed work-block provider event delivered through Curfew Sync.
    var onWorkBlockProviderEvent: (WorkBlockProviderEvent) -> Void = { _ in }
}

@MainActor
final class NoOpAccountSyncTransport: AccountSyncTransporting {
    func connect(deviceID _: UUID, callbacks _: AccountSyncTransportCallbacks) {}
    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}
    func disconnect() {}
}

/// Owns Curfew Account sync lifecycle and authenticated inbound domain events.
/// Generated-wire decoding happens in CurfewProtocolBridge; E2EE record
/// sealing happens before an outbound transport is allowed to send anything.
@MainActor
@Observable
final class AccountSyncEngine {
    private(set) var syncStatus: AccountSyncStatus = .accountFree
    private(set) var isActive = false
    private(set) var isMaintenancePaused = false
    /// Whether macOS keeps Curfew from sharing unlocks over the local network.
    private(set) var isNearbyUnlockBlocked = false

    @ObservationIgnored var onWakeStatusReceived: ((AccountWakeStatusUpdate) -> Void)?
    @ObservationIgnored var onSynchronizedReceived: ((Date) -> Void)?
    @ObservationIgnored var onRemoteOverrideReceived: ((AccountRemoteOverride?) -> Void)?
    @ObservationIgnored var onRemoteCommandResultReceived: ((RemoteCommandResult) -> Void)?
    @ObservationIgnored var onRemoteScheduleReceived: ((WeeklySchedule) -> Void)?
    @ObservationIgnored var onCheckpointSnapshotReceived: ((AccountCheckpointSnapshot) -> Void)?
    @ObservationIgnored var onUnlockSnapshotReceived: ((AccountUnlockSnapshot) -> Void)?
    @ObservationIgnored var onMorningReleasesReceived: (([MorningRelease]) -> Void)?
    @ObservationIgnored var onWorkBlockProviderEventReceived: ((WorkBlockProviderEvent) -> Void)?

    private let transport: any AccountSyncTransporting
    @ObservationIgnored private var hasPendingEncryptedChanges = false
    @ObservationIgnored private var hasUnpublishableLocalChanges = false
    /// A coordinator poll proves only the connection. Settings count as
    /// synchronized once a settings read in the same healthy stretch also
    /// verified, decrypted, and accepted the account's encrypted records.
    @ObservationIgnored private var connectionConfirmed = false
    @ObservationIgnored private var encryptedSettingsConfirmed = false
    @ObservationIgnored private var lifecycleGeneration = 0
    @ObservationIgnored private var requiresAuthentication = false

    init(transport: any AccountSyncTransporting) {
        self.transport = transport
    }

    func reconnectAfterAuthentication(enrollment: AccountDeviceEnrollment) async {
        guard !isMaintenancePaused else { return }
        lifecycleGeneration += 1
        let generation = lifecycleGeneration
        isActive = false
        if !requiresAuthentication {
            syncStatus = .connecting
        }
        await transport.disconnectAndWaitForPendingOperations()
        guard generation == lifecycleGeneration, !isMaintenancePaused else { return }
        requiresAuthentication = false
        start(enrollment: enrollment)
    }

    /// A server-side access denial stays terminal until the owner explicitly
    /// asks Curfew to check the same saved enrollment again. The coordinator
    /// still decides whether that enrollment has access.
    func retryAfterAccessReview(enrollment: AccountDeviceEnrollment) async {
        guard case .rejected(AccountSyncRejectionReason.accessDenied) = syncStatus,
              requiresAuthentication
        else { return }
        await reconnectAfterAuthentication(enrollment: enrollment)
    }

    func start(enrollment: AccountDeviceEnrollment) {
        guard !isActive, !isMaintenancePaused, !requiresAuthentication else { return }
        lifecycleGeneration += 1
        let generation = lifecycleGeneration
        isActive = true
        clearConfirmations()
        syncStatus = .connecting
        transport.connect(
            deviceID: enrollment.deviceID,
            callbacks: makeTransportCallbacks(generation: generation)
        )
    }

    private func makeTransportCallbacks(generation: Int) -> AccountSyncTransportCallbacks {
        AccountSyncTransportCallbacks(
            onSynchronized: { [weak self] date in
                guard let self, lifecycleGeneration == generation else { return }
                markSynchronized(at: date)
            },
            onOffline: { [weak self] in
                guard let self, lifecycleGeneration == generation else { return }
                markOffline()
            },
            onWakeStatus: { [weak self] status in
                guard let self, lifecycleGeneration == generation else { return }
                receiveAuthenticatedWakeStatus(status)
            },
            onRemoteOverride: { [weak self] override in
                guard let self, lifecycleGeneration == generation else { return }
                receiveAuthenticatedRemoteOverride(override)
            },
            onRemoteCommandResult: { [weak self] result in
                guard let self, lifecycleGeneration == generation else { return }
                receiveRemoteCommandResult(result)
            },
            onFailure: { [weak self] reason in
                guard let self, lifecycleGeneration == generation else { return }
                rejectAuthentication(reason)
            },
            onRemoteSchedule: { [weak self] schedule in
                guard let self, lifecycleGeneration == generation else { return }
                receiveAuthenticatedRemoteSchedule(schedule)
            },
            onCheckpointSnapshot: { [weak self] snapshot in
                self?.receiveCheckpointSnapshot(snapshot, generation: generation)
            },
            onUnlockSnapshot: unlockSnapshotCallback(generation: generation),
            onMorningReleases: { [weak self] releases in
                self?.receiveMorningReleases(releases, generation: generation)
            },
            onEncryptedSettingsRead: { [weak self] date in
                guard let self, lifecycleGeneration == generation else { return }
                markEncryptedSettingsRead(at: date)
            },
            onEncryptedSettingsPublished: { [weak self] date in
                guard let self, lifecycleGeneration == generation else { return }
                markEncryptedSettingsPublished(at: date)
            },
            onWorkBlockProviderEvent: { [weak self] event in
                guard let self, lifecycleGeneration == generation else { return }
                receiveWorkBlockProviderEvent(event)
            }
        )
    }

    private func receiveMorningReleases(_ releases: [MorningRelease], generation: Int) {
        guard lifecycleGeneration == generation, isActive else { return }
        onMorningReleasesReceived?(releases)
    }

    private func unlockSnapshotCallback(
        generation: Int
    ) -> (AccountUnlockSnapshot) -> Void {
        { [weak self] snapshot in
            guard let self, lifecycleGeneration == generation, isActive else { return }
            onUnlockSnapshotReceived?(snapshot)
        }
    }

    private func receiveCheckpointSnapshot(
        _ snapshot: AccountCheckpointSnapshot, generation: Int
    ) {
        guard lifecycleGeneration == generation, isActive else { return }
        onCheckpointSnapshotReceived?(snapshot)
    }

    func stop() {
        lifecycleGeneration += 1
        if isActive {
            transport.disconnect()
        }
        isActive = false
        hasPendingEncryptedChanges = false
        hasUnpublishableLocalChanges = false
        clearConfirmations()
        requiresAuthentication = false
        syncStatus = .accountFree
    }

    func pauseForMaintenance() async {
        lifecycleGeneration += 1
        isMaintenancePaused = true
        isActive = false
        if !requiresAuthentication {
            syncStatus = .offline
        }
        await transport.disconnectAndWaitForPendingOperations()
    }

    func resumeAfterMaintenance(enrollment: AccountDeviceEnrollment?) {
        isMaintenancePaused = false
        if let enrollment {
            start(enrollment: enrollment)
        }
    }

    func publishDeviceStatus(_ report: DeviceStatusReport, deviceID: UUID) {
        guard isActive else { return }
        transport.publishDeviceStatus(report, deviceID: deviceID)
    }

    /// Marks a local mutation as waiting for the E2EE writer. No plaintext
    /// settings value is accepted by this API.
    func noteLocalSettingsChanged() {
        guard isActive else { return }
        hasUnpublishableLocalChanges = true
        hasPendingEncryptedChanges = true
        syncStatus = .pendingEncryption
    }

    /// Seals and queues a local schedule edit for publication over E2EE sync.
    func publishLocalSchedule(
        _ schedule: WeeklySchedule,
        enrollment: AccountDeviceEnrollment
    ) {
        guard isActive else { return }
        hasPendingEncryptedChanges = true
        syncStatus = .pendingEncryption
        transport.publishLocalSchedule(schedule, enrollment: enrollment)
    }

    /// Seals and queues reflections the account does not hold yet.
    func publishReflections(_ reflections: [Reflection], enrollment: AccountDeviceEnrollment) {
        guard isActive, !reflections.isEmpty else { return }
        transport.publishReflections(reflections, enrollment: enrollment)
    }

    /// Seals and queues early unlocks the account does not hold yet.
    func publishUnlocks(_ unlocks: [EarlyUnlock], enrollment: AccountDeviceEnrollment) {
        guard isActive, !unlocks.isEmpty else { return }
        transport.publishUnlocks(unlocks, enrollment: enrollment)
    }

    /// Tells the account's other devices that this Mac was opened for the morning.
    func publishMorningRelease(_ release: MorningRelease, enrollment: AccountDeviceEnrollment) {
        guard isActive else { return }
        transport.publishMorningRelease(release, enrollment: enrollment)
    }

    func receiveAuthenticatedWakeStatus(_ update: AccountWakeStatusUpdate) {
        guard isActive else { return }
        onWakeStatusReceived?(update)
    }

    func receiveAuthenticatedRemoteOverride(_ override: AccountRemoteOverride?) {
        guard isActive else { return }
        onRemoteOverrideReceived?(override)
    }

    func receiveAuthenticatedRemoteSchedule(_ schedule: WeeklySchedule) {
        guard isActive else { return }
        onRemoteScheduleReceived?(schedule)
    }

    func receiveRemoteCommandResult(_ result: RemoteCommandResult) {
        guard isActive else { return }
        onRemoteCommandResultReceived?(result)
    }

    func receiveWorkBlockProviderEvent(_ event: WorkBlockProviderEvent) {
        guard isActive else { return }
        onWorkBlockProviderEventReceived?(event)
    }

    func markSynchronized(at date: Date) {
        guard isActive else { return }
        connectionConfirmed = true
        syncStatus = confirmedStatus(at: date)
        onSynchronizedReceived?(date)
    }

    /// Called after a settings poll read, verified, decrypted, and validated
    /// every account settings record, including when there are none yet. A
    /// failed or rejected read never calls this.
    func markEncryptedSettingsRead(at date: Date) {
        guard isActive else { return }
        encryptedSettingsConfirmed = true
        guard connectionConfirmed else { return }
        syncStatus = confirmedStatus(at: date)
    }

    func markEncryptedSettingsPublished(at date: Date) {
        guard isActive, !hasUnpublishableLocalChanges else { return }
        hasPendingEncryptedChanges = false
        guard connectionConfirmed else { return }
        syncStatus = confirmedStatus(at: date)
    }

    func markOffline() {
        guard isActive else { return }
        clearConfirmations()
        syncStatus = .offline
    }

    func reject(_ reason: String) {
        guard isActive else { return }
        clearConfirmations()
        syncStatus = .rejected(reason)
    }

    /// Local edits are not published yet, so an unpublished change keeps the
    /// account honest about waiting even after a successful read.
    private func confirmedStatus(at date: Date) -> AccountSyncStatus {
        encryptedSettingsConfirmed && !hasPendingEncryptedChanges
            ? .synchronized(date) : .pendingEncryption
    }

    private func clearConfirmations() {
        connectionConfirmed = false
        encryptedSettingsConfirmed = false
    }

    /// Only credential and coordinator-authorization failures terminate the
    /// transport. A rejected local wake projection or release write must not
    /// discard otherwise valid account credentials.
    func rejectAuthentication(_ reason: String) {
        guard isActive else { return }
        lifecycleGeneration += 1
        isActive = false
        requiresAuthentication = true
        clearConfirmations()
        syncStatus = .rejected(reason)
        transport.disconnect()
    }
}

extension AccountSyncEngine {
    /// Keeps the local network in step with the morning. Called on every tick.
    func updateNearbyUnlock(
        _ schedule: NearbyUnlockSchedule, mayAskForAccess: Bool, deviceID: UUID
    ) {
        let isBlocked = isActive && transport.updateNearbyUnlock(
            schedule, mayAskForAccess: mayAskForAccess, deviceID: deviceID
        )
        if isNearbyUnlockBlocked != isBlocked {
            isNearbyUnlockBlocked = isBlocked
        }
    }
}
