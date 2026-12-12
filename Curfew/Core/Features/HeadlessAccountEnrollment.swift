import CurfewKit
import Darwin
import Foundation

@MainActor
final class HeadlessAccountEnrollment {
    private let secrets: any AccountSecretStoring
    private let oauth: AccountOAuthEnrollmentService
    private let router: AccountOAuthCallbackRouter
    private let controller: AccountEnrollmentController

    init() {
        let secrets = KeychainAccountSecretStore()
        let router = AccountOAuthCallbackRouter()
        let oauth = AccountOAuthEnrollmentService(
            secretStore: secrets,
            callbackRouter: router,
            allowsHeadlessSignIn: true
        )
        self.secrets = secrets
        self.router = router
        self.oauth = oauth
        self.controller = AccountEnrollmentController(secretStore: secrets, oauth: oauth)
    }

    func run() async -> Int32 {
        prepareAuthorization()
        for _ in 0 ..< 12 {
            let previous = controller.state
            let wasReauthorizing = controller.requiresReauthorization
            if let result = await advance() {
                return result
            }
            if controller.state == previous,
               controller.requiresReauthorization == wasReauthorizing {
                return fail(
                    controller.enrollmentRetryError
                        ?? "The connection did not finish. Try again."
                )
            }
        }
        return fail("The connection did not finish. Try again.")
    }

    private func prepareAuthorization() {
        controller.authorizationURLObserver = { [router, oauth] url in
            print("\nOpen this link on your other Mac and approve the connection:")
            print(url.absoluteString)
            print("At the final Open Curfew button, copy its link address.")
            print("Do not open the link on the other Mac.")
            Task { @MainActor in
                while let input = await Self.readSecret("Paste the Open Curfew link: ") {
                    if let callback = URL(string: input), router.route(callback) {
                        return
                    }
                    print(
                        "That link does not match. Copy the current link and try again."
                    )
                }
                oauth.cancelSignIn()
            }
        }
    }

    private func advance() async -> Int32? {
        if controller.requiresReauthorization {
            await controller.reauthorizeSavedEnrollment()
            return nil
        }
        switch controller.state {
        case .accountFree, .finishDeviceConnection:
            await controller.signIn()
        case .finishDeviceRegistration:
            await controller.finishDeviceRegistration()
        case .finishRecoverySetup:
            await controller.finishRecoverySetup()
        case .saveRecoveryKey(let key, _):
            guard await confirmSavedKey(key) else { return 1 }
            _ = await controller.acknowledgeSavedRecoveryKey()
        case .enterRecoveryKey:
            guard let key = await Self.readSecret("Enter your existing Curfew Recovery Key: "),
                  !key.isEmpty else { return 1 }
            await controller.restore(recoveryKey: key)
        default:
            return terminalResult()
        }
        return nil
    }

    private func terminalResult() -> Int32 {
        switch controller.state {
        case .ready(let enrollment): activate(enrollment)
        case .failed(let message): fail(message)
        case .storageUnavailable:
            fail("Curfew cannot access account storage. Unlock this Mac and try again.")
        default: fail("The connection did not finish. Try again.")
        }
    }

    private func confirmSavedKey(_ key: String) async -> Bool {
        print("\nSave this new Curfew Recovery Key in a private place:\n\(key)")
        return await Self.readSecret("Type SAVED after saving the key: ") == "SAVED"
    }

    private func activate(_ enrollment: AccountDeviceEnrollment) -> Int32 {
        do {
            let pending = AccountEnrollmentPendingStore(secretStore: secrets)
            guard try pending.load() == .ready(enrollment) else {
                throw AccountOAuthEnrollmentError.invalidResponse
            }
            try pending.markHeadlessActivation(enrollment)
            DistributedNotificationCenter.default().postNotificationName(
                .headlessAccountEnrollmentReady,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return awaitAdoption(enrollment)
        } catch {
            return fail("Curfew could not save the account connection. Try again.")
        }
    }

    private func awaitAdoption(_ enrollment: AccountDeviceEnrollment) -> Int32 {
        let defaults = UserDefaults(suiteName: SharedPaths.defaultsSuiteName) ?? .standard
        let store = CurfewSettingsStore(defaults: defaults)
        for _ in 0 ..< 20 {
            defaults.synchronize()
            if store.load().accountSync.enrollment == enrollment {
                print("Curfew accepted this Mac's account connection.")
                return 0
            }
            usleep(250_000)
        }
        return fail("Account authorization is saved. Start Curfew to finish connecting this Mac.")
    }

    private func fail(_ message: String) -> Int32 {
        fputs("\(message)\n", stderr)
        return 1
    }

    private nonisolated static func readSecret(_ prompt: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var buffer = [CChar](repeating: 0, count: 4096)
                let value: String? = buffer.withUnsafeMutableBufferPointer { bytes in
                    guard readpassphrase(
                              prompt, bytes.baseAddress, bytes.count, RPP_REQUIRE_TTY
                          ) != nil,
                          let base = bytes.baseAddress else { return nil }
                    return String(cString: base)
                }
                _ = buffer.withUnsafeMutableBytes {
                    $0.initializeMemory(as: UInt8.self, repeating: 0)
                }
                continuation.resume(returning: value)
            }
        }
    }
}

extension Notification.Name {
    static let headlessAccountEnrollmentReady = Notification.Name(
        "studio.hypertext.curfew.headless-account-enrollment-ready"
    )
}
