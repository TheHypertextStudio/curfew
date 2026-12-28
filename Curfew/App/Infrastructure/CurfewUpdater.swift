import Combine
import Observation
import Sparkle

/// Sparkle delegate that hands off resident widget extensions cleanly before
/// an in-place update replaces the app bundle and relaunches.
@MainActor
final class CurfewUpdaterDelegate: NSObject, SPUUpdaterDelegate {
    private let onWillRelaunch: () -> Void

    init(onWillRelaunch: @escaping () -> Void) {
        self.onWillRelaunch = onWillRelaunch
    }

    func handleWillRelaunch() {
        onWillRelaunch()
    }

    func updaterWillRelaunchApplication(_: SPUUpdater) {
        handleWillRelaunch()
    }
}

/// Required Sparkle updater backing the app's update command.
@MainActor
@Observable
final class CurfewUpdater {
    static let isAvailable = true

    @ObservationIgnored private let performUpdateCheck: () -> Void
    @ObservationIgnored private var availabilitySubscription: AnyCancellable?
    @ObservationIgnored private var updaterDelegate: CurfewUpdaterDelegate?

    private(set) var canCheckForUpdates = false

    /// A started Sparkle asks on first launch whether to check automatically,
    /// and that window would cover a fixture on any Mac that never answered.
    /// A test host shares its app identity with an installed Curfew Dev, so a
    /// check there would be recorded in that app's own settings.
    nonisolated static func startsUpdater(isDemoFixture: Bool, hostsUnitTests: Bool) -> Bool {
        !isDemoFixture && !hostsUnitTests
    }

    convenience init() {
        let delegate = CurfewUpdaterDelegate {
            WidgetUpgradeCoordinator.live().prepareForInPlaceUpdate()
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: Self.startsUpdater(
                isDemoFixture: RuntimeEnvironment.isDemoFixture,
                hostsUnitTests: RuntimeEnvironment.hostsUnitTests
            ),
            updaterDelegate: delegate,
            userDriverDelegate: nil
        )
        self.init(
            availability: controller.updater.publisher(for: \.canCheckForUpdates)
                .eraseToAnyPublisher(),
            delegate: delegate
        ) {
            controller.checkForUpdates(nil)
        }
    }

    /// Sparkle publishes availability on the main thread, including after an
    /// update dialog is canceled or fails. Keep observing for the whole session
    /// instead of freezing the menu at its startup or in-flight value.
    init(
        availability: AnyPublisher<Bool, Never>,
        delegate: CurfewUpdaterDelegate? = nil,
        check: @escaping () -> Void
    ) {
        self.performUpdateCheck = check
        self.updaterDelegate = delegate
        self.availabilitySubscription = availability.sink { [weak self] available in
            self?.canCheckForUpdates = available
        }
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        performUpdateCheck()
    }
}
