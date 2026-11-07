import Combine
import CurfewKit
import CurfewProtocolBridge
import CurfewProtocols
import Foundation

/// Prepares one window for review on the owner's other enrolled devices.
@MainActor
final class CommitmentSharingController: ObservableObject {
    struct Preview {
        let goal: CommitmentTimeGoal
        let enrollment: CurfewKit.AccountDeviceEnrollment
        let window: CommitmentSchedule.Occurrence
        let targets: [UUID]
        let reviewedDevices: [CurfewProtocols.AccountDeviceEnrollment]
    }

    @Published private(set) var busy = false
    @Published private(set) var messages: [UUID: String] = [:]
    @Published private(set) var preparedGoalIDs: Set<UUID> = []
    @Published private(set) var statusUnavailable = false
    private let goals = CommitmentTimeGoalStore()
    private let occurrences = CommitmentOccurrenceStore()
    private let transport = NativeAccountSyncTransport()
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    func refreshPreparedGoals() {
        do {
            let active = try occurrences.load().filter { $0.endsAt > now() }
            guard !active.isEmpty else {
                preparedGoalIDs = []
                statusUnavailable = false
                return
            }
            guard let enrollment = try currentEnrollment() else {
                statusUnavailable = true
                return
            }
            let outbox = EncryptedRecordOutbox(
                url: SharedPaths.applicationSupport
                    .appendingPathComponent("encrypted-record-outbox.json"),
                writerDeviceID: enrollment.deviceID
            )
            preparedGoalIDs = try Set(active.filter {
                try outbox.hasVersionedRecord($0.occurrenceID)
            }.map(\.goalID))
            statusUnavailable = false
        } catch {
            statusUnavailable = true
        }
    }

    func prepare(_ goal: CommitmentTimeGoal) async -> Preview? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            guard try goals.load().contains(goal),
                  let enrollment = try CurfewSettingsStore.production().loadChecked().accountSync
                      .enrollment,
                  let window = goal.schedule.currentOrNextOccurrence(at: now())
            else { throw NativeAccountSyncError.missingCredentials }
            let devices = try await enrolledDevices(enrollment)
            guard try currentEnrollment() == enrollment, try goals.load().contains(goal) else {
                throw NativeAccountSyncError.invalidResponse
            }
            let targets = try otherDeviceIDs(devices, local: enrollment)
            guard !targets.isEmpty else {
                messages[goal.id] = "Connect another device before sharing this window."
                return nil
            }
            guard targets.count <= 32 else {
                messages[goal.id] = "This window can be shared with up to 32 other devices."
                return nil
            }
            messages.removeValue(forKey: goal.id)
            return Preview(
                goal: goal, enrollment: enrollment, window: window, targets: targets,
                reviewedDevices: devices
            )
        } catch {
            messages[goal.id] = "Couldn’t load your devices. Check your account and try again."
            return nil
        }
    }

    func share(_ preview: Preview) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let devices = try await enrolledDevices(preview.enrollment)
            guard try currentEnrollment() == preview.enrollment,
                  try otherDeviceIDs(devices, local: preview.enrollment) == preview.targets,
                  try ProtocolV2Bridge.sameEnrollments(preview.reviewedDevices, devices),
                  preview.goal.schedule.currentOrNextOccurrence(at: now()) == preview.window
            else {
                messages[preview.goal.id] = "Your devices or schedule changed. Please review again."
                return
            }
            let outbox = EncryptedRecordOutbox(
                url: SharedPaths.applicationSupport
                    .appendingPathComponent("encrypted-record-outbox.json"),
                writerDeviceID: preview.enrollment.deviceID
            )
            let service = DocketTimeGoalConnection().service(store: goals)
            let publisher = CommitmentResultPublisher(service: service, occurrences: occurrences)
            let coordinator = CommitmentSharingCoordinator(
                goals: goals, occurrences: occurrences, outbox: outbox, now: now
            )
            let outcome = try coordinator.share(
                goal: preview.goal,
                writerDeviceID: preview.enrollment.deviceID
            ) {
                try publisher.enqueueOffer(
                    occurrenceID: $0.occurrenceID, enrollment: preview.enrollment,
                    targets: preview.targets, enrolledDevices: devices
                )
            }
            refreshPreparedGoals()
            messages[preview.goal.id] = outcome == .queued
                ? "Queued for your devices. Each device still needs setup."
                : "This window was already prepared for your devices."
        } catch {
            refreshPreparedGoals()
            messages[preview.goal.id] = "Couldn’t share this window. Check your account and retry."
        }
    }

    private func currentEnrollment() throws -> CurfewKit.AccountDeviceEnrollment? {
        try CurfewSettingsStore.production().loadChecked().accountSync.enrollment
    }

    private func enrolledDevices(
        _ enrollment: CurfewKit.AccountDeviceEnrollment
    ) async throws -> [CurfewProtocols.AccountDeviceEnrollment] {
        let credentials = try transport.currentCredentials(deviceID: enrollment.deviceID)
        guard let data = try await transport.authorizedHTTP.get(
            path: "/sync/devices", deviceID: enrollment.deviceID,
            accessToken: credentials.accessToken,
            signingPrivateKey: credentials.keys.signingPrivateKey
        ), data.count <= 131_072 else { throw NativeAccountSyncError.invalidResponse }
        return try JSONDecoder().decode([CurfewProtocols.AccountDeviceEnrollment].self, from: data)
    }

    private func otherDeviceIDs(
        _ devices: [CurfewProtocols.AccountDeviceEnrollment],
        local: CurfewKit.AccountDeviceEnrollment
    ) throws -> [UUID] {
        let localID = local.deviceID.uuidString.lowercased()
        guard devices.filter({ $0.deviceID == localID && $0.keyEpoch == local.keyEpoch }).count == 1
        else { throw NativeAccountSyncError.invalidResponse }
        let ids = try devices.filter { $0.deviceID != localID }.map { device in
            guard let id = UUID(uuidString: device.deviceID),
                  id.uuidString.lowercased() == device.deviceID
            else { throw NativeAccountSyncError.invalidResponse }
            return id
        }
        guard Set(ids).count == ids.count else { throw NativeAccountSyncError.invalidResponse }
        return ids.sorted { $0.uuidString < $1.uuidString }
    }
}
