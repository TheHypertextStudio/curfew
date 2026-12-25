#if DEBUG
    import CurfewKit
    import Foundation

    /// The `background-sunrise` scenario: the real Sunrise screen with its live
    /// hold on the keyboard, for UI tests that type and click as a person does.
    @MainActor
    extension CurfewAppModel {
        /// How long an unattended Sunrise may cover the screen. A UI test that
        /// dies cannot close the app, and nothing else would uncover the Mac.
        private static let longestAcceptanceSunrise: TimeInterval = 240

        /// Waits `CURFEW_SUNRISE_DELAY` seconds, so a test can first use the
        /// main window or open something the screen then covers.
        func scheduleAcceptanceSunrise() {
            let delay = ProcessInfo.processInfo.environment["CURFEW_SUNRISE_DELAY"]
                .flatMap(TimeInterval.init) ?? 5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.openAcceptanceSunrise()
            }
            DispatchQueue.main.asyncAfter(
                deadline: .now() + delay + Self.longestAcceptanceSunrise
            ) {
                exit(EXIT_FAILURE)
            }
        }

        /// Opens Sunrise the way a launch on an unanswered morning does.
        func openAcceptanceSunrise() {
            evaluateReflectionGates(previousPhase: .dayOff)
            start()
            recordBackgroundAcceptanceState()
        }
    }
#endif
