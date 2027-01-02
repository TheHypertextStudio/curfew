import CurfewKit
import Observation

/// Holds the one account enrollment that Settings and first-run setup share,
/// so a sign-in survives closing either window.
///
/// The controller is built on first use. Building it reads and can migrate
/// Keychain items, which a launch that never opens either window must not do.
@MainActor
final class AccountEnrollmentOwner {
    private let makeController: @MainActor () -> AccountEnrollmentController
    private var createdController: AccountEnrollmentController?
    private weak var boundModel: CurfewAppModel?
    private var isTracking = false

    /// The shared controller, created the first time a window asks for it.
    var controller: AccountEnrollmentController {
        if let createdController {
            return createdController
        }
        let created = makeController()
        createdController = created
        startTrackingIfReady()
        return created
    }

    init(
        makeController: @escaping @MainActor () -> AccountEnrollmentController =
            AccountEnrollmentController.settingsController
    ) {
        self.makeController = makeController
    }

    /// Binds enrollment completion to `model` so browser OAuth persists
    /// `.ready(enrollment)` even when Settings or setup has been closed.
    func bind(to model: CurfewAppModel) {
        boundModel = model
        startTrackingIfReady()
    }

    private func startTrackingIfReady() {
        guard !isTracking, boundModel != nil, createdController != nil else { return }
        isTracking = true
        trackEnrollment()
    }

    private func trackEnrollment() {
        guard let controller = createdController, let model = boundModel else {
            isTracking = false
            return
        }
        let state = withObservationTracking {
            controller.state
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.trackEnrollment()
            }
        }
        if case .ready(let enrollment) = state,
           model.settings.accountSync.enrollment != enrollment {
            model.settings.accountSync.enrollment = enrollment
        }
    }
}
