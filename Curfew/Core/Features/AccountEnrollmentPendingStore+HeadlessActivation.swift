import CurfewKit
import Foundation

/// The marker `curfew --ssh-enroll` leaves for the running app to adopt.
extension AccountEnrollmentPendingStore {
    func markHeadlessActivation(_ enrollment: CurfewKit.AccountDeviceEnrollment) throws {
        guard try load() == .ready(enrollment) else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        try secretStore.save(JSONEncoder().encode(enrollment), for: Self.headlessActivationKey)
    }

    func headlessActivation() throws -> CurfewKit.AccountDeviceEnrollment? {
        guard let data = try secretStore.data(for: Self.headlessActivationKey) else { return nil }
        let enrollment = try JSONDecoder().decode(
            CurfewKit.AccountDeviceEnrollment.self, from: data
        )
        guard try load() == .ready(enrollment) else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        return enrollment
    }

    func clearHeadlessActivation(_ enrollment: CurfewKit.AccountDeviceEnrollment) throws {
        guard try headlessActivation() == enrollment else { return }
        try secretStore.delete(Self.headlessActivationKey)
    }

    /// The enrollment a running app should adopt from a finished SSH
    /// enrollment, or nil when there is nothing to adopt.
    ///
    /// The marker is trusted only when it names this Mac's own ready
    /// enrollment. Anything else is discarded, so a forged marker or
    /// notification cannot swap in another identity. A marker for the
    /// enrollment the app already uses is consumed. A marker is kept while
    /// the app uses a different enrollment, so it never replaces one.
    func pendingHeadlessAdoption(
        current: CurfewKit.AccountDeviceEnrollment?
    ) throws -> CurfewKit.AccountDeviceEnrollment? {
        guard let data = try secretStore.data(for: Self.headlessActivationKey) else { return nil }
        guard let marker = try? JSONDecoder().decode(
            CurfewKit.AccountDeviceEnrollment.self, from: data
        ), try load() == .ready(marker) else {
            try secretStore.delete(Self.headlessActivationKey)
            return nil
        }
        switch current {
        case nil:
            return marker
        case marker:
            try secretStore.delete(Self.headlessActivationKey)
            return nil
        default:
            return nil
        }
    }
}
