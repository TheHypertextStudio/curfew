/// Holds the one account enrollment that Settings and first-run setup share,
/// so a sign-in survives closing either window.
///
/// The controller is built on first use. Building it reads and can migrate
/// Keychain items, which a launch that never opens either window must not do.
@MainActor
final class AccountEnrollmentOwner {
    private let makeController: @MainActor () -> AccountEnrollmentController

    /// The shared controller, created the first time a window asks for it.
    private(set) lazy var controller = makeController()

    init(
        makeController: @escaping @MainActor () -> AccountEnrollmentController =
            AccountEnrollmentController.settingsController
    ) {
        self.makeController = makeController
    }
}
