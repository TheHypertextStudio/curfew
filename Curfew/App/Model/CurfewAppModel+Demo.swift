import CurfewKit

#if DEBUG
    import AppKit
    import Foundation

    /// Demo-fixture wiring for `CurfewAppModel`. Builds a model backed by
    /// throwaway stores seeded with curated state (see ``DemoFixture``) and
    /// drives it into a chosen surface for marketing / debug capture.
    ///
    /// Release cannot select a fixture. Ordinary captures stay disarmed;
    /// the background-enforcement fixture runs the real timer with a controlled
    /// clock, temporary stores, and shutdown disabled. Keyboard interception
    /// requires an explicit opt-in in a signed staging bundle.
    @MainActor
    extension CurfewAppModel {
        /// Constructs a demo model backed by an ephemeral `UserDefaults` suite
        /// and a temporary on-disk activity log so the user's real settings and
        /// history are never touched. The scenario is applied separately via
        /// ``applyDemoScenario(_:)`` once the scene is on screen.
        static func demoModel(
            backgroundEnforcement: Bool = false,
            locksAtDeadline: Bool = true,
            review: DemoReviewState = .current,
            showsFirstRun: Bool = ProcessInfo.processInfo
                .environment["CURFEW_DEMO_SCENARIO"] == "getting-started",
            clock: Date? = nil
        ) -> CurfewAppModel {
            // Default arguments are evaluated off the main actor, where the
            // capture host cannot be read.
            let clock = clock ?? CurfewCollateralHost.clock
            let now = clock ?? Date()
            let settingsStore = makeDemoSettingsStore(
                firstRun: showsFirstRun, review: review, scheduleIsOn: clock != nil
            )
            configureBackgroundDemo(settingsStore, enabled: backgroundEnforcement)
            let workingTime = DemoFixture.referenceTime(for: .overview, now: now)
            let lockedTime = DemoFixture.referenceTime(for: .lockout, now: now)
            let deadline = Bundle.main
                .object(forInfoDictionaryKey: "CurfewAcceptanceDeadline") as? Date
                ?? now.addingTimeInterval(5)
            let journal = demoJournalSample(now: now, includesToday: clock != nil)
            return CurfewAppModel(
                settingsStore: settingsStore,
                appRouter: SystemAppRouter(),
                isDemoSession: true,
                featureFlags: demoFeatureFlags(backgroundEnforcement: backgroundEnforcement),
                activityRecorder: makeDemoActivityRecorder(now: now, journal: journal),
                reflectionState: ReflectionRuntimeState(
                    recorder: DemoReflectionRecorder(entries: journal.reflections)
                ),
                notificationManager: NoOpWarningNotificationManager(),
                licenseGate: LicenseGate(defaults: UserDefaults(suiteName: "CurfewDemoLicense")),
                accountSyncEngine: AccountSyncEngine(transport: NoOpAccountSyncTransport()),
                privilegedHelperManager: PrivilegedHelperManager(
                    daemonService: DemoAppService(), loginItemService: DemoAppService(),
                    daemonRPC: DemoDaemonRPC()
                ),
                lockoutDeadlineStore: LockoutDeadlineStore(
                    recordURL: FileManager.default
                        .temporaryDirectory
                        .appendingPathComponent("CurfewDemo-\(UUID().uuidString).json")
                ),
                accessibilityAuthorization: demoAccessibility(backgroundEnforcement, review),
                browserNativeRuntime: makeDemoBrowserRuntime(
                    defaults: settingsStore.storageDefaults,
                    now: now
                ),
                runtimeNow: backgroundEnforcement ? workingTime : now,
                enforcementClock: backgroundEnforcement
                    ? { locksAtDeadline && Date() >= deadline ? lockedTime : workingTime } : Date
                    .init,
                backgroundAcceptance: backgroundEnforcement
            )
        }

        private static func demoFeatureFlags(backgroundEnforcement: Bool) -> FeatureFlags {
            if backgroundEnforcement || DemoReviewState.current == .accountHelperHidden {
                return .default
            }
            guard DemoReviewState.current.enablesPreviewConnections else { return .shippingV1 }
            return FeatureFlags(
                widgetKitEnabled: true,
                cloudSyncEnabled: true,
                mcpServerEnabled: true,
                privilegedHelperEnabled: true,
                calendarEnabled: true
            )
        }

        /// Applies the scenario after launch: pins the presented clock, swaps
        /// in the synthetic evaluation, and opens the right surface. Called
        /// from `CurfewApp` once the run loop has spun so windows and screens
        /// are ready.
        ///
        /// A collateral capture passes its `clock`: the demo then shows that
        /// date and time, and stops before the stage's covering windows, which
        /// ``CurfewCollateralHost`` replaces with ordinary ones.
        func applyDemoScenario(
            _ scenario: DemoScenario, clock: Date? = nil
        ) {
            let clock = clock ?? CurfewCollateralHost.clock
            if scenario == .backgroundEnforcement {
                start()
                recordBackgroundAcceptanceState()
                return
            }
            if scenario == .backgroundSunrise {
                scheduleAcceptanceSunrise()
                return
            }
            // Force the app to the foreground. Demo launches (especially the
            // first one under XCUITest) otherwise sometimes settle in
            // "Running Background", which both spoils captures and trips the
            // UI-test activation check. A capture that asked to stay behind is
            // left where it is.
            if !RuntimeEnvironment.staysBehindForCapture {
                NSApp.activate(ignoringOtherApps: true)
            }

            presentDemoState(for: scenario, clock: clock)
            openDemoSurface(for: scenario, isCapture: clock != nil)
        }

        /// Shows the scenario's time and evaluation. A capture's clock stands
        /// still, so only other demos play the rest clock.
        private func presentDemoState(for scenario: DemoScenario, clock: Date?) {
            currentTime = clock ?? DemoFixture.referenceTime(for: scenario, now: Date())
            state = DemoFixture.evaluation(for: scenario, now: currentTime)
            lockoutMessage = DemoFixture.lockoutMessage
            if let clock, scenario == .lockout {
                applyDemoRestState(.restNight, clock: clock)
            }
            applyDemoReviewState(DemoReviewState.current, clock: clock)
            guard clock == nil else { return }
            playDemoRestClock()
            if reflectionState.demoRestClock != nil {
                startEnforcementReassertionObservers()
            }
        }

        private func openDemoSurface(for scenario: DemoScenario, isCapture: Bool) {
            switch scenario {
            case .settings:
                if DemoReviewState
                    .current == .normal {
                    privilegedHelperManager.seedDemoUnavailableError()
                }
                openSettings()
            case .gettingStarted:
                if ![DemoReviewState.setupReview, .setupReviewDenied].contains(.current) {
                    settings.hasCompletedInitialSetup = DemoFixture.setupStep
                        .map(FirstRunStep.afterCommit.contains) ?? false
                }
                showGettingStarted()
            case .overview, .configuration, .thisWeek, .menuBar, .backgroundEnforcement,
                 .backgroundSunrise:
                break
            case .warning, .earlyWarning, .lockout, .reel:
                guard !isCapture else { break }
                // Defer one more run-loop turn so the overlay windows land
                // above the just-created main window.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    curfewStage.follow(self)
                }
            }
        }

        private static func configureBackgroundDemo(
            _ store: CurfewSettingsStore, enabled: Bool
        ) {
            guard enabled else { return }
            var settings = store.load()
            for day in Weekday.allCases {
                settings.schedule.rules[day] = DayRule(
                    isDayOff: false, lockMinutes: 18 * 60, unlockMinutes: 7 * 60
                )
            }
            store.save(settings)
            store.saveAutomaticScheduleConsent(true)
        }

        private static func demoAccessibility(
            _ backgroundEnforcement: Bool, _ review: DemoReviewState
        ) -> any AccessibilityAuthorizing {
            if backgroundEnforcement, RuntimeEnvironment.shouldInstallKeyboardInterceptor {
                return SystemAccessibilityAuthorization()
            }
            return DemoAccessibilityAuthorization(trusted: review != .setupReviewDenied)
        }

        /// The setup window reads its first screen as it appears, which is
        /// before the scenario is applied, so a reviewed setup is complete
        /// from the start. `scheduleIsOn` turns the weekly schedule on once
        /// setup is complete, so a capture's Schedule agrees with its Today.
        private static func makeDemoSettingsStore(
            firstRun: Bool, review: DemoReviewState, scheduleIsOn: Bool
        ) -> CurfewSettingsStore {
            // Deliberately not a dotted sub-domain of the bundle identifier —
            // `UserDefaults(suiteName:)` rejects names that look like the app's
            // own domain ("nonsensical suite") and silently no-ops.
            let suiteName = "CurfewDemoFixture"
            // Start from a clean slate every launch so prior runs can't leak.
            UserDefaults().removePersistentDomain(forName: suiteName)
            let defaults = UserDefaults(suiteName: suiteName) ?? .standard
            let store = CurfewSettingsStore(defaults: defaults)
            var settings = DemoFixture.demoSettings()
            if firstRun, ![.setupReview, .setupReviewDenied].contains(review) {
                let step = DemoFixture.setupStep
                settings.hasCompletedInitialSetup = step
                    .map(FirstRunStep.afterCommit.contains) ?? false
                if let step {
                    SetupProgressStore(defaults: defaults).save(DemoFixture.setupProgress(at: step))
                }
            }
            store.save(settings)
            if scheduleIsOn, settings.hasCompletedInitialSetup {
                store.saveAutomaticScheduleConsent(true)
            }
            // Consume the first-run flag so onboarding doesn't auto-open; the
            // `gettingStarted` scenario opens it explicitly instead.
            _ = store.consumeShouldShowInitialSetup()
            return store
        }

        /// About eleven months of Journal history ending yesterday, so the
        /// Journal has days to draw. Only this Debug-only demo model reads it;
        /// it lands in the demo's temporary stores, never the user's.
        /// `includesToday` adds this morning's answers, once Sunrise has asked.
        private static func demoJournalSample(
            now: Date, includesToday: Bool
        ) -> JournalSampleData.Sample {
            let calendar = Calendar.current
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
            let sample = JournalSampleData.make(endingOn: yesterday, calendar: calendar)
            guard includesToday else { return sample }
            return sample.addingMorning(of: now, calendar: calendar)
        }

        private static func makeDemoActivityRecorder(
            now: Date,
            journal: JournalSampleData.Sample
        ) -> any ActivityRecording {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("curfew-demo-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
                let store = try ActivityStore(directory: directory)
                // The Journal sample carries its own more time and overrides,
                // so only the fixture's lockout days are kept beside it.
                // A capture shows a chosen hour, so nothing after it has happened yet.
                let latest = CurfewCollateralHost.clock ?? .distantFuture
                let lockoutDays = DemoFixture.seededActivityEvents(now: now).filter {
                    $0.kind != .extensionGranted && $0.kind != .overrideGranted
                        && $0.timestamp <= latest
                }
                for event in lockoutDays + journal.events {
                    try? store.append(event)
                }
                return ActivityRecorder(store: store)
            } catch {
                return NullActivityRecording()
            }
        }

        private static func makeDemoBrowserRuntime(
            defaults: UserDefaults,
            now: Date
        ) -> BrowserNativeRuntime {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                "curfew-demo-browser-\(UUID().uuidString)",
                isDirectory: true
            )
            let nativeStore = BrowserNativeStore(directory: directory)
            do {
                try nativeStore.activate()
                try nativeStore.recordHeartbeat(
                    origin: "chrome-extension://curfew-demo",
                    at: now
                )
            } catch {
                preconditionFailure("The browser demo store could not be created: \(error)")
            }

            let credentials = DocketCredentialStore(secretStore: DemoBrowserSecretStore())
            do {
                try credentials.save(DocketOAuthTokens(
                    accessToken: "demo-access-token",
                    refreshToken: "demo-refresh-token",
                    expiresAt: now.addingTimeInterval(3600)
                ))
            } catch {
                preconditionFailure("The browser demo credentials could not be created: \(error)")
            }
            let coordinator = DocketBrowserPolicyCoordinator(
                credentials: credentials,
                oauth: DemoDocketOAuth()
            )
            let runtime = BrowserNativeRuntime(
                store: nativeStore,
                coordinator: coordinator,
                workBlocks: makeDemoWorkBlocks(),
                statusClock: { now },
                startupIsAllowed: { false }
            )
            coordinator.seedDemo(DemoFixture.browserActiveWork(at: now), at: now)
            BrowserIntegrationSettingsStore(defaults: defaults)
                .save(DemoFixture.browserIntegrationSettings())
            return runtime
        }

        private static func makeDemoWorkBlocks() -> WorkBlockCoordinator {
            let workBlocks = WorkBlockCoordinator(store: WorkBlockStore(
                directory: FileManager.default.temporaryDirectory.appendingPathComponent(
                    "curfew-demo-work-blocks-\(UUID().uuidString)", isDirectory: true
                )
            ))
            DemoFixture.workBlockProfiles().forEach(workBlocks.saveProfile)
            return workBlocks
        }
    }

    private final class DemoBrowserSecretStore: AccountSecretStoring {
        private var values: [String: Data] = [:]

        func data(for account: String) throws -> Data? {
            values[account]
        }

        func save(_ data: Data, for account: String) throws {
            values[account] = data
        }

        func delete(_ account: String) throws {
            values.removeValue(forKey: account)
        }
    }

    @MainActor
    private final class DemoDocketOAuth: DocketOAuthAuthorizing {
        func connect(at _: Date) async throws -> DocketOAuthTokens {
            throw DocketClientError.unavailable
        }

        func refresh(now _: Date) async throws -> DocketOAuthTokens {
            throw DocketClientError.unavailable
        }
    }
#endif
