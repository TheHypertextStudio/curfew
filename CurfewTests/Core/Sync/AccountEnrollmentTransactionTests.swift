import AppKit
@testable import Curfew
@testable import CurfewKit
import Foundation
import Testing

struct AccountEnrollmentTransactionTests {
    @MainActor
    @Test("A second enrollment cannot start while another is in progress")
    func simultaneousEnrollmentsDoNotOverwriteEachOther() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let lockURL = root.appendingPathComponent("enrollment.lock")
        let suspended = SuspendedAccountOAuthEnrollment()
        let first = AccountEnrollmentController(
            secretStore: EnrollmentRecoveryMemorySecretStore(),
            oauth: suspended,
            devices: FailingAccountDeviceEnrollment(),
            transactionLockTestURL: lockURL
        )
        let secondSecrets = EnrollmentRecoveryMemorySecretStore()
        let second = AccountEnrollmentController(
            secretStore: secondSecrets,
            oauth: CountingAccountOAuthEnrollment(secretStore: secondSecrets),
            devices: FailingAccountDeviceEnrollment(),
            transactionLockTestURL: lockURL
        )
        let firstAttempt = Task { await first.signIn() }
        await suspended.waitUntilStarted()

        await second.signIn()

        guard case .failed = second.state else {
            suspended.fail()
            await firstAttempt.value
            Issue.record("The second enrollment must stop before writing credentials")
            return
        }
        suspended.fail()
        await firstAttempt.value
    }
}
