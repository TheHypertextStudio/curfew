import CurfewKit
import CurfewProtocols
import Foundation

final class AccountEnrollmentPendingStore {
    private static let readyKey = "pending-account-enrollment-ready"
    private static let headlessActivationKey = "headless-account-activation"
    private static let authorizedConnectionKey = "pending-account-authorized-connection"
    private static let existingKeyRecoveryKey = "pending-account-existing-key-recovery"
    private let secretStore: any AccountSecretStoring

    init(secretStore: any AccountSecretStoring) {
        self.secretStore = secretStore
    }

    func save(enrollment: CurfewKit.AccountDeviceEnrollment, recoveryKey: String?) throws {
        if let checkpoint = try loadRecoverySetup(), let recoveryKey {
            guard checkpoint.receiptData != nil,
                  checkpoint.recoveryKeySaved != true,
                  checkpoint.enrollment == enrollment,
                  checkpoint.recoveryKey == recoveryKey
            else { throw AccountOAuthEnrollmentError.invalidResponse }
            // A receipt-backed checkpoint already represents the displayed
            // Recovery Key. Replacing it would discard the upload envelope.
            return
        }
        if let checkpoint = try loadExistingKeyRecovery() {
            guard recoveryKey == nil, checkpoint.enrollment == enrollment else {
                throw AccountOAuthEnrollmentError.invalidResponse
            }
            return
        }
        try secretStore.save(JSONEncoder().encode(enrollment), for: "pending-account-enrollment")
        if let recoveryKey {
            try secretStore.save(Data(recoveryKey.utf8), for: "pending-recovery-key")
        } else {
            try secretStore.delete("pending-recovery-key")
        }
        try secretStore.delete("pending-recovery-setup")
        try clearAuthorizedConnection()
    }

    func saveAuthorizedConnection(grant: AccountOAuthGrant, deviceID: UUID) throws {
        let checkpoint = AccountAuthorizedConnectionCheckpoint(
            oauthState: grant.state,
            pkceChallenge: grant.codeChallenge,
            accountUserID: grant.subjectID,
            deviceID: deviceID
        )
        try secretStore.save(
            JSONEncoder().encode(checkpoint),
            for: Self.authorizedConnectionKey
        )
    }

    func loadAuthorizedConnection() throws -> AccountAuthorizedConnection? {
        guard let data = try secretStore.data(for: Self.authorizedConnectionKey) else { return nil }
        let checkpoint = try JSONDecoder().decode(
            AccountAuthorizedConnectionCheckpoint.self,
            from: data
        )
        guard let accessData = try secretStore.data(for: "oauth-access-token"),
              let refreshData = try secretStore.data(for: "oauth-refresh-token")
        else { throw AccountOAuthTokenRefreshError.missingCredentials }
        guard let accessToken = String(data: accessData, encoding: .utf8),
              let refreshToken = String(data: refreshData, encoding: .utf8),
              !accessToken.isEmpty, !refreshToken.isEmpty
        else { throw AccountOAuthEnrollmentError.invalidResponse }
        return AccountAuthorizedConnection(
            grant: AccountOAuthGrant(
                tokens: AccountOAuthTokens(
                    accessToken: accessToken,
                    refreshToken: refreshToken
                ),
                state: checkpoint.oauthState,
                codeChallenge: checkpoint.pkceChallenge,
                subjectID: checkpoint.accountUserID
            ),
            deviceID: checkpoint.deviceID
        )
    }

    func clearAuthorizedConnection() throws {
        try secretStore.delete(Self.authorizedConnectionKey)
    }

    func saveRecoverySetup(
        enrollment: CurfewKit.AccountDeviceEnrollment,
        recoveryKey: String,
        recoveryEnvelope: RecoveryKeyEnvelope,
        receiptData: Data,
        oauthState: String = "",
        pkceChallenge: String = ""
    ) throws {
        try save(AccountRecoverySetupCheckpoint(
            enrollment: enrollment,
            recoveryKey: recoveryKey,
            recoveryEnvelope: recoveryEnvelope,
            oauthState: oauthState,
            pkceChallenge: pkceChallenge,
            receiptData: receiptData
        ))
    }

    func saveDeviceRegistration(
        enrollment: CurfewKit.AccountDeviceEnrollment,
        recoveryKey: String,
        recoveryEnvelope: RecoveryKeyEnvelope,
        oauthState: String,
        pkceChallenge: String,
        accountUserID: String? = nil
    ) throws {
        try save(AccountRecoverySetupCheckpoint(
            enrollment: enrollment,
            recoveryKey: recoveryKey,
            recoveryEnvelope: recoveryEnvelope,
            oauthState: oauthState,
            pkceChallenge: pkceChallenge,
            accountUserID: accountUserID,
            receiptData: nil,
            needsRecoveryLookup: true
        ))
    }

    func saveRegistrationReceipt(_ receiptData: Data) throws {
        guard let checkpoint = try loadRecoverySetup() else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        try save(checkpoint.updating(receiptData: receiptData))
    }

    func markRecoveryKeySaved() throws {
        guard let checkpoint = try loadRecoverySetup(), checkpoint.receiptData != nil,
              checkpoint.needsRecoveryLookup != true else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        try save(checkpoint.updating(recoveryKeySaved: true))
    }

    func markRecoveryLookupComplete() throws {
        guard let checkpoint = try loadRecoverySetup(), checkpoint.receiptData != nil else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        try save(checkpoint.updating(needsRecoveryLookup: false))
    }

    func saveExistingKeyRecovery(from checkpoint: AccountRecoverySetupCheckpoint) throws {
        guard let receiptData = checkpoint.receiptData else {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        let userID = try checkpoint.expectedAccountUserID()
        let receipt = try NativeDeviceEnrollmentReceipt(data: receiptData)
        guard receipt.deviceID == checkpoint.enrollment.deviceID.uuidString.lowercased(),
              receipt.userID == userID
        else { throw AccountOAuthEnrollmentError.invalidResponse }
        let recovery = AccountExistingKeyRecoveryCheckpoint(
            enrollment: checkpoint.enrollment,
            receiptData: receiptData
        )
        try secretStore.save(JSONEncoder().encode(recovery), for: Self.existingKeyRecoveryKey)
        try secretStore.delete("pending-recovery-setup")
        try secretStore.delete("pending-recovery-key")
        try secretStore.delete("pending-account-enrollment")
        try clearAuthorizedConnection()
    }

    func loadExistingKeyRecovery() throws -> AccountExistingKeyRecoveryCheckpoint? {
        guard let data = try secretStore.data(for: Self.existingKeyRecoveryKey) else { return nil }
        return try JSONDecoder().decode(AccountExistingKeyRecoveryCheckpoint.self, from: data)
    }

    /// Records the completed enrollment before removing any earlier checkpoint.
    /// Loading prioritizes this marker, so a crash during cleanup can never
    /// roll a server-complete enrollment back into recovery setup.
    func markReady(_ enrollment: CurfewKit.AccountDeviceEnrollment) throws {
        try secretStore.save(JSONEncoder().encode(enrollment), for: Self.readyKey)
        if let marker = try secretStore.data(for: Self.headlessActivationKey),
           (try? JSONDecoder().decode(CurfewKit.AccountDeviceEnrollment.self, from: marker))
           != enrollment {
            try secretStore.delete(Self.headlessActivationKey)
        }
        try secretStore.delete("pending-account-enrollment")
        try secretStore.delete("pending-recovery-key")
        try secretStore.delete("pending-recovery-setup")
        try secretStore.delete(Self.existingKeyRecoveryKey)
        try clearAuthorizedConnection()
    }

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

    private func save(_ checkpoint: AccountRecoverySetupCheckpoint) throws {
        try secretStore.save(JSONEncoder().encode(checkpoint), for: "pending-recovery-setup")
        try clearAuthorizedConnection()
    }

    func loadRecoverySetup() throws -> AccountRecoverySetupCheckpoint? {
        guard let data = try secretStore.data(for: "pending-recovery-setup") else { return nil }
        return try JSONDecoder().decode(AccountRecoverySetupCheckpoint.self, from: data)
    }

    func load() throws -> AccountEnrollmentUIState? {
        if let data = try secretStore.data(for: Self.readyKey) {
            return try .ready(JSONDecoder().decode(
                CurfewKit.AccountDeviceEnrollment.self,
                from: data
            ))
        }
        if let checkpoint = try loadExistingKeyRecovery() {
            return .enterRecoveryKey(checkpoint.enrollment)
        }
        if let checkpoint = try loadRecoverySetup() {
            if checkpoint.receiptData == nil || checkpoint.needsRecoveryLookup == true {
                return .finishDeviceRegistration(checkpoint.recoveryKey, checkpoint.enrollment)
            }
            return checkpoint.recoveryKeySaved == true
                ? .finishRecoverySetup(checkpoint.recoveryKey, checkpoint.enrollment)
                : .saveRecoveryKey(checkpoint.recoveryKey, checkpoint.enrollment)
        }
        if let data = try secretStore.data(for: "pending-account-enrollment") {
            let enrollment = try JSONDecoder().decode(
                CurfewKit.AccountDeviceEnrollment.self,
                from: data
            )
            if let keyData = try secretStore.data(for: "pending-recovery-key"),
               let key = String(data: keyData, encoding: .utf8),
               !key.isEmpty {
                return .saveRecoveryKey(key, enrollment)
            }
            return .enterRecoveryKey(enrollment)
        }
        if try loadAuthorizedConnection() != nil {
            return .finishDeviceConnection
        }
        return nil
    }

    func clear() throws {
        try secretStore.delete(Self.headlessActivationKey)
        try secretStore.delete(Self.readyKey)
        try secretStore.delete("pending-account-enrollment")
        try secretStore.delete("pending-recovery-key")
        try secretStore.delete("pending-recovery-setup")
        try secretStore.delete(Self.existingKeyRecoveryKey)
        try clearAuthorizedConnection()
    }
}

struct AccountExistingKeyRecoveryCheckpoint: Codable {
    let enrollment: CurfewKit.AccountDeviceEnrollment
    let receiptData: Data

    func expectedAccountUserID() throws -> String {
        let receipt = try NativeDeviceEnrollmentReceipt(data: receiptData)
        guard receipt.deviceID == enrollment.deviceID.uuidString.lowercased(),
              !receipt.userID.isEmpty,
              receipt.userID.utf8.count <= 128
        else { throw AccountOAuthEnrollmentError.invalidResponse }
        return receipt.userID
    }
}

struct AccountAuthorizedConnectionCheckpoint: Codable {
    let oauthState: String
    let pkceChallenge: String
    let accountUserID: String?
    let deviceID: UUID
}

struct AccountAuthorizedConnection {
    let grant: AccountOAuthGrant
    let deviceID: UUID
}

struct AccountRecoverySetupCheckpoint: Codable {
    let enrollment: CurfewKit.AccountDeviceEnrollment
    let recoveryKey: String
    let recoveryEnvelope: RecoveryKeyEnvelope
    let oauthState: String
    let pkceChallenge: String
    let accountUserID: String?
    let receiptData: Data?
    let recoveryKeySaved: Bool?
    let needsRecoveryLookup: Bool?

    init(
        enrollment: CurfewKit.AccountDeviceEnrollment,
        recoveryKey: String,
        recoveryEnvelope: RecoveryKeyEnvelope,
        oauthState: String,
        pkceChallenge: String,
        accountUserID: String? = nil,
        receiptData: Data?,
        recoveryKeySaved: Bool? = false,
        needsRecoveryLookup: Bool? = nil
    ) {
        self.enrollment = enrollment
        self.recoveryKey = recoveryKey
        self.recoveryEnvelope = recoveryEnvelope
        self.oauthState = oauthState
        self.pkceChallenge = pkceChallenge
        self.accountUserID = accountUserID
        self.receiptData = receiptData
        self.recoveryKeySaved = recoveryKeySaved
        self.needsRecoveryLookup = needsRecoveryLookup
    }

    func updating(
        receiptData: Data? = nil,
        recoveryKeySaved: Bool? = nil,
        needsRecoveryLookup: Bool? = nil
    ) -> AccountRecoverySetupCheckpoint {
        AccountRecoverySetupCheckpoint(
            enrollment: enrollment,
            recoveryKey: recoveryKey,
            recoveryEnvelope: recoveryEnvelope,
            oauthState: oauthState,
            pkceChallenge: pkceChallenge,
            accountUserID: accountUserID,
            receiptData: receiptData ?? self.receiptData,
            recoveryKeySaved: recoveryKeySaved ?? self.recoveryKeySaved,
            needsRecoveryLookup: needsRecoveryLookup ?? self.needsRecoveryLookup
        )
    }

    func expectedAccountUserID() throws -> String {
        let receiptUserID = try receiptData
            .map { try NativeDeviceEnrollmentReceipt(data: $0).userID }
        if let accountUserID, let receiptUserID, accountUserID != receiptUserID {
            throw AccountOAuthEnrollmentError.invalidResponse
        }
        guard let userID = accountUserID ?? receiptUserID,
              !userID.isEmpty,
              userID.utf8.count <= 128
        else { throw AccountOAuthEnrollmentError.invalidResponse }
        return userID
    }
}
