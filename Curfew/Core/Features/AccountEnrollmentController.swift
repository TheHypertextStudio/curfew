import AppKit
import CurfewKit
import CurfewProtocols
import Foundation
import Observation

@MainActor
@Observable
final class AccountEnrollmentController {
    var state: AccountEnrollmentUIState = .accountFree
    private(set) var isFinishingEnrollment = false
    var enrollmentRetryError: String?
    private(set) var requiresReauthorization = false
    private(set) var canReauthorizeSavedEnrollment = true
    var browserSignInURL: URL?

    let secretStore: any AccountSecretStoring
    private let oauth: any AccountOAuthEnrolling
    private let devices: any AccountDeviceEnrolling
    private let pending: AccountEnrollmentPendingStore
    let remoteCommandEnrollmentStore: RemoteCommandEnrollmentStore
    private let authorizationLinkClipboard: any AccountAuthorizationLinkCopying
    @ObservationIgnored private var activeSignInTask: Task<AccountOAuthGrant, any Error>?
    @ObservationIgnored var signInCancellationRequested = false
    @ObservationIgnored weak var presentationWindow: NSWindow?

    init(
        secretStore: any AccountSecretStoring = KeychainAccountSecretStore(),
        oauth: (any AccountOAuthEnrolling)? = nil,
        devices: (any AccountDeviceEnrolling)? = nil,
        remoteCommandEnrollmentStore: RemoteCommandEnrollmentStore? = nil,
        authorizationLinkClipboard: (any AccountAuthorizationLinkCopying)? = nil
    ) {
        self.secretStore = secretStore
        self.oauth = oauth ?? AccountOAuthEnrollmentService(secretStore: secretStore)
        self.devices = devices ?? NativeAccountDeviceEnrollmentService(secretStore: secretStore)
        self.pending = AccountEnrollmentPendingStore(secretStore: secretStore)
        self.remoteCommandEnrollmentStore = remoteCommandEnrollmentStore
            ?? RemoteCommandEnrollmentStore(recordURL: SharedPaths.remoteCommandEnrollment)
        self.authorizationLinkClipboard = authorizationLinkClipboard
            ?? SystemAccountAuthorizationLinkClipboard()
        reloadSavedEnrollment()
    }

    func reloadSavedEnrollment() {
        do {
            let moved = try AccountDomainAuthorizationMigration.prepare(
                store: secretStore,
                endpoints: .current
            )
            state = try pending.load() ?? .accountFree
            if moved {
                requireSavedEnrollmentReauthorization()
            }
            switch state {
            case .finishDeviceRegistration, .finishRecoverySetup, .enterRecoveryKey:
                if try !OAuthCredentials(secretStore: secretStore).hasUsableTokenPair {
                    requireSavedEnrollmentReauthorization()
                }
            default:
                break
            }
        } catch AccountOAuthTokenRefreshError.missingCredentials {
            requireReauthorization()
        } catch {
            state = .storageUnavailable
        }
    }

    func markReconnectedEnrollmentReady(_ enrollment: CurfewKit.AccountDeviceEnrollment) throws {
        try pending.markReady(enrollment)
        requiresReauthorization = false
        enrollmentRetryError = nil
        state = .ready(enrollment)
    }

    @discardableResult
    func reconnectEnrolledMac(_ enrollment: CurfewKit.AccountDeviceEnrollment) async -> Bool {
        await AccountReadyReauthorization.reconnect(enrollment, using: self)
    }

    func signIn() async {
        if case .ready(let enrollment) = state {
            await reconnectEnrolledMac(enrollment)
            return
        }
        if case .finishDeviceConnection = state {
            await resumeAuthorizedConnection()
            return
        }
        guard AccountEnrollmentSignInPolicy.canStart(from: state) else { return }
        signInCancellationRequested = false
        state = .signingIn
        browserSignInURL = nil
        let grant: AccountOAuthGrant
        do {
            grant = try await authenticate()
        } catch AccountOAuthEnrollmentError.browserCompletedConnectionFailed {
            state = .failed(AccountEnrollmentFailureCopy.browserCompleted)
            return
        } catch is CancellationError {
            state = .accountFree
            return
        } catch {
            state = .failed(AccountEnrollmentFailureCopy.authorization)
            return
        }
        let identifier: UUID
        do {
            identifier = try AccountDeviceIdentityStore(secretStore: secretStore)
                .loadOrCreateDeviceID()
            try pending.saveAuthorizedConnection(grant: grant, deviceID: identifier)
        } catch {
            state = .storageUnavailable
            return
        }
        await connectDevice(grant: grant, deviceID: identifier)
    }

    private func resumeAuthorizedConnection() async {
        do {
            guard let checkpoint = try pending.loadAuthorizedConnection() else {
                reloadSavedEnrollment()
                return
            }
            await connectDevice(grant: checkpoint.grant, deviceID: checkpoint.deviceID)
        } catch AccountOAuthTokenRefreshError.missingCredentials {
            requireReauthorization()
        } catch {
            state = .storageUnavailable
        }
    }

    private func connectDevice(grant: AccountOAuthGrant, deviceID: UUID) async {
        state = .connectingDevice
        enrollmentRetryError = nil
        do {
            let outcome = try await devices.enroll(grant: grant, deviceID: deviceID)
            switch outcome {
            case .finishDeviceRegistration(let key, let enrollment):
                state = .finishDeviceRegistration(key, enrollment)
            case .finishRecoverySetup(let key, let enrollment):
                state = .finishRecoverySetup(key, enrollment)
            case .saveRecoveryKey(let key, let enrollment):
                try pending.save(enrollment: enrollment, recoveryKey: key)
                state = .saveRecoveryKey(key, enrollment)
            case .enterRecoveryKey(let enrollment):
                try pending.save(enrollment: enrollment, recoveryKey: nil)
                state = .enterRecoveryKey(enrollment)
            case .ready(let enrollment):
                try pending.markReady(enrollment)
                state = .ready(enrollment)
            }
        } catch AccountOAuthTokenRefreshError.rejected {
            requireReauthorization()
        } catch {
            reloadSavedEnrollment()
            if case .accountFree = state {
                state = .failed(AccountEnrollmentFailureCopy.deviceConnection)
            } else if case .storageUnavailable = state {
                return
            }
            enrollmentRetryError = AccountEnrollmentFailureCopy.deviceConnection
        }
    }

    func authenticate(expectedAccountUserID: String? = nil) async throws
        -> AccountOAuthGrant {
        let savedCredentials: OAuthCredentials? = if expectedAccountUserID != nil {
            try OAuthCredentials(secretStore: secretStore)
        } else {
            nil
        }
        let authorizationURLHandler: @MainActor (URL) -> Void = { [weak self] authorizationURL in
            self?.browserSignInURL = authorizationURL
        }
        let authentication = Task {
            if let expectedAccountUserID {
                try await oauth.reauthorize(
                    expectedAccountUserID: expectedAccountUserID,
                    presentationWindow: presentationWindow,
                    authorizationURLHandler: authorizationURLHandler
                )
            } else {
                try await oauth.signIn(
                    presentationWindow: presentationWindow,
                    authorizationURLHandler: authorizationURLHandler
                )
            }
        }
        activeSignInTask = authentication
        defer {
            activeSignInTask = nil
            browserSignInURL = nil
            authorizationLinkClipboard.clearIfUnchanged()
        }
        let grant = try await authentication.value
        if signInCancellationRequested {
            if let savedCredentials {
                try savedCredentials.restoreIfCurrentGrant(grant, to: secretStore)
            } else {
                try OAuthCredentials.discardIfCurrentGrant(grant, from: secretStore)
            }
            throw CancellationError()
        }
        return grant
    }

    func cancelSignIn() {
        guard case .signingIn = state else { return }
        signInCancellationRequested = true
        activeSignInTask?.cancel()
        oauth.cancelSignIn()
    }

    @discardableResult
    func copyBrowserSignInLink() -> Bool {
        guard let browserSignInURL else { return false }
        authorizationLinkClipboard.copy(browserSignInURL)
        return true
    }

    func finishDeviceRegistration() async {
        guard !isFinishingEnrollment,
              case .finishDeviceRegistration(let key, let enrollment) = state else { return }
        isFinishingEnrollment = true
        enrollmentRetryError = nil
        defer { isFinishingEnrollment = false }
        do {
            try await apply(devices.resumeDeviceRegistration(
                recoveryKey: key,
                enrollment: enrollment
            ))
        } catch AccountOAuthTokenRefreshError.rejected,
              AccountOAuthTokenRefreshError.missingCredentials {
            requireSavedEnrollmentReauthorization()
        } catch {
            enrollmentRetryError = AccountEnrollmentFailureCopy.retryConnection
        }
    }

    func finishRecoverySetup() async {
        guard !isFinishingEnrollment,
              case .finishRecoverySetup(let key, let enrollment) = state else { return }
        isFinishingEnrollment = true
        enrollmentRetryError = nil
        defer { isFinishingEnrollment = false }
        do {
            try await apply(devices.resumeRecoverySetup(
                recoveryKey: key,
                enrollment: enrollment
            ))
        } catch AccountOAuthTokenRefreshError.rejected,
              AccountOAuthTokenRefreshError.missingCredentials {
            requireSavedEnrollmentReauthorization()
        } catch {
            enrollmentRetryError = AccountEnrollmentFailureCopy.retryConnection
        }
    }
}

extension AccountEnrollmentController {
    func reauthorizeSavedEnrollment() async {
        guard requiresReauthorization, canReauthorizeSavedEnrollment else { return }
        let savedState = state
        guard let step = SavedEnrollmentReauthorizationStep(state: savedState) else { return }
        let expectedAccountUserID: String
        do {
            expectedAccountUserID = try accountUserID(for: step)
        } catch AccountOAuthEnrollmentError.invalidResponse {
            canReauthorizeSavedEnrollment = false
            enrollmentRetryError = AccountEnrollmentFailureCopy.unanchoredCheckpoint
            return
        } catch {
            enrollmentRetryError = AccountEnrollmentFailureCopy.retryConnection
            return
        }
        signInCancellationRequested = false
        state = .signingIn
        browserSignInURL = nil
        do {
            _ = try await authenticate(expectedAccountUserID: expectedAccountUserID)
            state = savedState
            requiresReauthorization = false
            enrollmentRetryError = nil
            switch step {
            case .deviceRegistration:
                await finishDeviceRegistration()
            case .recoverySetup:
                await finishRecoverySetup()
            case .existingKeyRecovery:
                break
            }
        } catch AccountOAuthEnrollmentError.accountMismatch {
            state = savedState
            enrollmentRetryError = AccountEnrollmentFailureCopy.wrongAccount
        } catch OAuthCredentialPersistenceError.storageUnavailable {
            state = .storageUnavailable
        } catch {
            state = savedState
            enrollmentRetryError = AccountEnrollmentFailureCopy.reauthorization
        }
    }

    private func accountUserID(for step: SavedEnrollmentReauthorizationStep) throws -> String {
        switch step {
        case .deviceRegistration, .recoverySetup:
            guard let checkpoint = try pending.loadRecoverySetup() else {
                throw AccountOAuthEnrollmentError.invalidResponse
            }
            return try checkpoint.expectedAccountUserID()
        case .existingKeyRecovery:
            guard let checkpoint = try pending.loadExistingKeyRecovery() else {
                throw AccountOAuthEnrollmentError.invalidResponse
            }
            return try checkpoint.expectedAccountUserID()
        }
    }

    private func apply(_ outcome: NativeAccountEnrollmentState) throws {
        switch outcome {
        case .finishDeviceRegistration(let key, let enrollment):
            state = .finishDeviceRegistration(key, enrollment)
        case .finishRecoverySetup(let key, let enrollment):
            state = .finishRecoverySetup(key, enrollment)
        case .saveRecoveryKey(let key, let enrollment):
            try pending.save(enrollment: enrollment, recoveryKey: key)
            state = .saveRecoveryKey(key, enrollment)
        case .enterRecoveryKey(let enrollment):
            try pending.save(enrollment: enrollment, recoveryKey: nil)
            state = .enterRecoveryKey(enrollment)
        case .ready(let enrollment):
            state = .ready(enrollment)
        }
    }

    func restore(recoveryKey: String) async {
        guard case .enterRecoveryKey(let enrollment) = state,
              !requiresReauthorization else { return }
        enrollmentRetryError = nil
        do {
            let restored = try await devices.restore(
                recoveryKey: recoveryKey.trimmingCharacters(in: .whitespacesAndNewlines),
                enrollment: enrollment
            )
            try pending.markReady(restored)
            state = .ready(restored)
        } catch AccountOAuthTokenRefreshError.rejected,
              AccountOAuthTokenRefreshError.missingCredentials {
            state = .enterRecoveryKey(enrollment)
            requireSavedEnrollmentReauthorization()
        } catch {
            state = .enterRecoveryKey(enrollment)
            enrollmentRetryError = "Curfew couldn’t restore encrypted data. "
                + "Check the Recovery Key and your connection, then try again."
        }
    }

    func acknowledgeSavedRecoveryKey() async -> CurfewKit.AccountDeviceEnrollment? {
        guard !isFinishingEnrollment,
              case .saveRecoveryKey(let key, let enrollment) = state else { return nil }
        isFinishingEnrollment = true
        enrollmentRetryError = nil
        defer { isFinishingEnrollment = false }
        do {
            try await apply(devices.acknowledgeSavedRecoveryKey(
                recoveryKey: key,
                enrollment: enrollment
            ))
            guard case .ready(let completed) = state else { return nil }
            return completed
        } catch AccountOAuthTokenRefreshError.rejected,
              AccountOAuthTokenRefreshError.missingCredentials {
            state = .finishRecoverySetup(key, enrollment)
            requireSavedEnrollmentReauthorization()
            return nil
        } catch {
            state = .finishRecoverySetup(key, enrollment)
            enrollmentRetryError = AccountEnrollmentFailureCopy.retryConnection
            return nil
        }
    }
}

private extension AccountEnrollmentController {
    func requireSavedEnrollmentReauthorization() {
        requiresReauthorization = true
        canReauthorizeSavedEnrollment = true
        enrollmentRetryError = AccountEnrollmentFailureCopy.reauthorization
    }

    func requireReauthorization() {
        do {
            try pending.clearAuthorizedConnection()
            state = try pending.load() ?? .failed(AccountEnrollmentFailureCopy.reauthorization)
        } catch {
            state = .storageUnavailable
        }
    }
}
