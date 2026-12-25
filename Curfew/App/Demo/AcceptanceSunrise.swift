#if DEBUG
    import AppKit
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
        ///
        /// `CURFEW_SUNRISE_ALERT` opens one of Curfew's own alerts `before`
        /// Sunrise or `during` it. Everything here runs on timers, because an
        /// alert opened from the main queue holds up whatever else waits there.
        func scheduleAcceptanceSunrise() {
            let environment = ProcessInfo.processInfo.environment
            let delay = environment["CURFEW_SUNRISE_DELAY"].flatMap(TimeInterval.init) ?? 5
            startBeforeAcceptanceSunrise()
            after(delay) { [weak self] in self?.openAcceptanceSunrise() }
            after(delay + Self.longestAcceptanceSunrise) { exit(EXIT_FAILURE) }
            switch environment["CURFEW_SUNRISE_ALERT"] {
            case "before": after(max(0, delay - 3)) { Self.openOwnAlert() }
            case "during": after(delay + 2) { Self.openOwnAlert() }
            default: break
            }
        }

        private func after(_ delay: TimeInterval, _ run: @escaping @MainActor () -> Void) {
            let timer = Timer(timeInterval: delay, repeats: false) { _ in
                MainActor.assumeIsolated { run() }
            }
            RunLoop.main.add(timer, forMode: .common)
        }

        /// The alert the updater shows, opened from the main queue as it does.
        private static func openOwnAlert() {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "You're up to date!"
                alert.runModal()
            }
        }

        /// Turns Curfew on with no morning questions yet, as on a day that is
        /// already under way. Today only shows its field while Curfew is on.
        func startBeforeAcceptanceSunrise() {
            reflectionState.configuration.morningEnabled = false
            start()
        }

        /// Opens Sunrise the way a launch on an unanswered morning does.
        func openAcceptanceSunrise() {
            reflectionState.configuration.morningEnabled = true
            evaluateReflectionGates(previousPhase: .dayOff)
            start()
            recordBackgroundAcceptanceState()
        }
    }
#endif
