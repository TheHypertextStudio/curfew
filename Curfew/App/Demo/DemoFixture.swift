import CurfewKit

#if DEBUG
    import Foundation

    /// Which surface / enforcement state the demo fixture should present.
    ///
    /// Selected at launch via the `CURFEW_DEMO_SCENARIO` environment variable
    /// (see ``CurfewApp``). Raw values are the stable tokens shared with the
    /// UI tests and `collateral/matrix.json`, which pass these exact strings,
    /// so renaming a case is a wire-format change.
    ///
    /// Demo mode is compiled only into Debug builds: Release builds neither
    /// ship the fixture nor expose the launch flag, so a notarised app can
    /// never be driven into a seeded, shutdown-disabled state.
    enum DemoScenario: String, CaseIterable {
        /// Main window, Overview pane — status + This Week rollup.
        case overview
        /// Main window, Configuration pane (embedded settings).
        case configuration
        /// Standalone tabbed Settings window.
        case settings
        /// First-run onboarding window.
        case gettingStarted = "getting-started"
        /// Overview pane, used to frame the This Week rollup.
        case thisWeek = "this-week"
        /// Menu bar popover (driven by the capture harness clicking the item).
        case menuBar = "menu-bar"
        /// Pre-lockout warning phase — dim overlay + floating countdown.
        case warning
        /// First warning, with a dismissible notice and no dimming.
        case earlyWarning = "early-warning"
        /// Full-screen lockout overlay.
        case lockout
        /// Walkthrough scenario used by the video harness.
        case reel
        /// The real night lock, enforced from the background.
        case backgroundEnforcement = "background-enforcement"
        /// The real Sunrise screen, holding the keyboard as it does each morning.
        case backgroundSunrise = "background-sunrise"

        /// Whether this scenario runs live enforcement against throwaway stores.
        var runsLiveEnforcement: Bool {
            self == .backgroundEnforcement || self == .backgroundSunrise
        }

        /// The main-window sidebar section this scenario should open on, or
        /// `nil` when the scenario doesn't pin a section.
        var initialSection: MainWorkspaceSection? {
            switch self {
            case .configuration:
                .schedule
            case .thisWeek:
                .journal
            case .overview, .gettingStarted, .menuBar, .warning, .earlyWarning, .lockout, .reel,
                 .settings,
                 .backgroundEnforcement, .backgroundSunrise:
                .today
            }
        }

        /// Whether this scenario renders one of the enforcement overlays
        /// (warning dim / lockout) rather than a normal window.
        var showsOverlay: Bool {
            switch self {
            case .warning, .earlyWarning, .lockout, .reel:
                true
            case .overview, .configuration, .settings, .gettingStarted, .thisWeek, .menuBar,
                 .backgroundEnforcement, .backgroundSunrise:
                false
            }
        }
    }

    /// Pure builders for the curated state a demo launch is seeded with.
    ///
    /// Everything here is a value-typed factory with no I/O so the seeding
    /// logic can be unit-tested directly (see `DemoFixtureTests`). The model
    /// glue that wires these into ephemeral stores lives in
    /// `CurfewAppModel+Demo.swift`.
    enum DemoFixture {
        /// Believable override justification shown in the seeded activity log.
        static let overrideReason =
            "The fundraiser opens tomorrow morning and the posts will not upload."

        /// Encouragement line shown on the demo lockout overlay. Fixed (rather
        /// than rotated) so captures are reproducible.
        static let lockoutMessage = "Your scheduled work hours have ended."

        /// Curated settings for a demo launch: a clean 9-to-5 schedule with
        /// onboarding marked complete, auto-shutdown off (defence-in-depth
        /// against the capture machine powering off), and MCP disabled so the
        /// demo process never binds the control sockets.
        static func demoSettings() -> CurfewSettings {
            var settings = CurfewSettings.default
            // The scenarios' lock and warning times assume a 6 PM curfew,
            // which the default schedule does not have.
            settings.schedule = .standardNineToFive
            settings.hasCompletedInitialSetup = true
            settings.autoShutdownEnabled = false
            settings.mcpEnabled = false
            settings.mcpHTTPEnabled = false
            return settings
        }

        /// The setup screen a launch opens on, from `CURFEW_DEMO_SETUP_STEP`.
        static var setupStep: FirstRunStep? {
            setupStep(named: ProcessInfo.processInfo.environment["CURFEW_DEMO_SETUP_STEP"])
        }

        static func setupStep(named name: String?) -> FirstRunStep? {
            FirstRunStep.order.first { name == "\($0)" }
        }

        /// Setup progress saved on `step`, as a person who chose the weekly
        /// schedule would have left it.
        static func setupProgress(at step: FirstRunStep) -> InitialSetupProgress {
            let order = FirstRunStep.order
            let hasChosen = (order.firstIndex(of: step) ?? 0)
                > (order.firstIndex(of: .schedule) ?? 0)
            return InitialSetupProgress(
                step: step.rawValue,
                usesWeeklySchedule: hasChosen ? true : nil,
                offersOptional: FirstRunStep.afterCommit.contains(step) ? true : nil
            )
        }

        static func browserIntegrationSettings() -> BrowserIntegrationSettings {
            guard let mapping = try? WorkDestinationMapping.validated(
                id: "demo-instagram",
                selector: .task("spring-fundraiser-posts"),
                destination: "https://instagram.com",
                scopeKind: .origin
            ) else {
                preconditionFailure("The browser demo mapping must remain valid.")
            }
            return BrowserIntegrationSettings(
                docketConnectedOnce: true,
                chromeConnectedOnce: true,
                enforcementEnabled: true,
                mappings: [mapping]
            )
        }

        /// Allow lists saved by the library's outreach lead. The demo Docket
        /// task names the fundraiser, so its block uses that profile.
        static func workBlockProfiles() -> [WorkBlockProfile] {
            func profile(
                _ name: String, apps: Set<String>, sites: [String], isDefault: Bool = false
            ) -> WorkBlockProfile {
                WorkBlockProfile(
                    name: name,
                    allowList: WorkBlockAllowList(
                        applicationBundleIDs: apps,
                        webScopes: Set(sites.compactMap {
                            try? BrowserDestinationScope.validatedOrigin($0)
                        })
                    ),
                    isDefault: isDefault
                )
            }
            return [
                profile(
                    "Fundraiser",
                    apps: ["com.apple.iWork.Pages", "com.apple.Photos", "com.apple.mail"],
                    sites: ["https://instagram.com", "https://harborstreetlibrary.example"]
                ),
                profile(
                    "Story time",
                    apps: ["com.apple.Notes", "com.apple.Music"],
                    sites: ["https://harborstreetlibrary.example"]
                ),
                profile(
                    "Everyday work",
                    apps: ["com.apple.mail", "com.apple.iCal", "com.apple.Notes"],
                    sites: ["https://harborstreetlibrary.example"],
                    isDefault: true
                )
            ]
        }

        static func browserActiveWork(at date: Date) -> DocketActiveWork {
            DocketActiveWork(
                observedAt: date,
                tracking: .paused,
                recordID: "demo-work-session",
                task: DocketActiveWorkTask(
                    id: "spring-fundraiser-posts",
                    organizationID: "harbor-street-library",
                    title: "Draft the spring fundraiser posts",
                    description: "Write the posts that open the spring fundraiser.",
                    stateType: "started",
                    workspace: .init(
                        id: "harbor-street-library-workspace", name: "Harbor Street Library"
                    ),
                    project: .init(
                        id: "spring-fundraiser",
                        name: "Spring fundraiser",
                        summary: nil
                    ),
                    labels: [.init(id: "social", name: "Social")],
                    references: []
                )
            )
        }

        /// A week of attractive-but-plausible activity: a three-day lockout
        /// streak, two extensions, and one override. Timestamped relative to
        /// `now` so the events land in the current calendar week.
        static func seededActivityEvents(
            now: Date,
            calendar: Calendar = .current
        ) -> [ActivityEvent] {
            let startOfToday = calendar.startOfDay(for: now)
            var events: [ActivityEvent] = []

            // Three consecutive lockout days ending today → streak of 3.
            for dayOffset in [-2, -1, 0] {
                guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday),
                      let lockoutAt = calendar.date(byAdding: .hour, value: 18, to: day)
                else { continue }
                events.append(ActivityEvent(
                    timestamp: lockoutAt,
                    gateKind: GateKind.curfew,
                    kind: .sessionEnded,
                    minutesValue: nil,
                    note: nil
                ))
                events.append(ActivityEvent(
                    timestamp: lockoutAt.addingTimeInterval(60),
                    gateKind: GateKind.curfew,
                    kind: .lockoutStarted,
                    minutesValue: nil,
                    note: nil
                ))
            }

            // Two extensions (15 min each) on two of those days.
            for dayOffset in [-2, 0] {
                guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday),
                      let grantedAt = calendar.date(byAdding: .hour, value: 17, to: day)
                else { continue }
                events.append(ActivityEvent(
                    timestamp: grantedAt,
                    gateKind: GateKind.curfew,
                    kind: .extensionGranted,
                    minutesValue: 15,
                    note: nil
                ))
            }

            // One override yesterday with a believable justification.
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
               let grantedAt = calendar.date(byAdding: .hour, value: 19, to: yesterday) {
                events.append(ActivityEvent(
                    timestamp: grantedAt,
                    gateKind: GateKind.curfew,
                    kind: .overrideGranted,
                    minutesValue: 30,
                    note: overrideReason
                ))
            }

            return events
        }

        /// The "now" presented for a scenario. Pinned to a flattering wall
        /// time on today's date so the lockout clock reads like a real
        /// evening and the Overview countdown looks mid-workday, regardless
        /// of when the capture actually runs.
        static func referenceTime(
            for scenario: DemoScenario,
            now: Date,
            calendar: Calendar = .current
        ) -> Date {
            let (hour, minute): (Int, Int)
            switch scenario {
            case .lockout, .reel:
                (hour, minute) = (22, 47)
            case .warning:
                (hour, minute) = (17, 58)
            case .earlyWarning:
                (hour, minute) = (17, 30)
            case .overview, .configuration, .settings, .gettingStarted, .thisWeek, .menuBar,
                 .backgroundEnforcement, .backgroundSunrise:
                (hour, minute) = (14, 30)
            }
            return dateToday(at: hour, minute: minute, now: now, calendar: calendar) ?? now
        }

        /// The synthetic enforcement evaluation backing a scenario. Demo mode
        /// sets `CurfewAppModel.state` to this directly and never arms the
        /// tick loop, so the engine never overwrites it (and auto-shutdown,
        /// which only advances inside the tick, can never fire).
        static func evaluation(
            for scenario: DemoScenario,
            now: Date,
            calendar: Calendar = .current
        ) -> CurfewEvaluation {
            let unlock = dateTomorrow(at: 7, minute: 0, now: now, calendar: calendar)
                ?? now.addingTimeInterval(8 * 3600)

            switch scenario {
            case .lockout, .reel:
                let lock = dateToday(at: 22, minute: 0, now: now, calendar: calendar)
                    ?? now.addingTimeInterval(-3600)
                return .locked(lockDate: lock, unlockDate: unlock)

            case .warning:
                let lock = dateToday(at: 18, minute: 0, now: now, calendar: calendar)
                    ?? now.addingTimeInterval(120)
                let minutesRemaining = max(1, Int(ceil(lock.timeIntervalSince(now) / 60)))
                return CurfewEvaluation(
                    phase: .warning,
                    warningStage: .twoMinutes,
                    minutesRemaining: min(minutesRemaining, 2),
                    canRequestExtension: false,
                    lockDate: lock,
                    unlockDate: unlock
                )

            case .earlyWarning:
                let lock = dateToday(at: 18, minute: 0, now: now, calendar: calendar)
                    ?? now.addingTimeInterval(30 * 60)
                return CurfewEvaluation(
                    phase: .warning,
                    warningStage: .thirtyMinutes,
                    minutesRemaining: 30,
                    canRequestExtension: true,
                    lockDate: lock,
                    unlockDate: unlock
                )

            case .overview, .configuration, .settings, .gettingStarted, .thisWeek, .menuBar,
                 .backgroundEnforcement, .backgroundSunrise:
                let lock = dateToday(at: 18, minute: 0, now: now, calendar: calendar)
                    ?? now.addingTimeInterval(3 * 3600)
                let minutesRemaining = max(1, Int(ceil(lock.timeIntervalSince(now) / 60)))
                return CurfewEvaluation(
                    phase: .working,
                    warningStage: .none,
                    minutesRemaining: minutesRemaining,
                    canRequestExtension: false,
                    lockDate: lock,
                    unlockDate: unlock
                )
            }
        }

        private static func dateToday(
            at hour: Int,
            minute: Int,
            now: Date,
            calendar: Calendar
        ) -> Date? {
            calendar.date(
                bySettingHour: hour,
                minute: minute,
                second: 0,
                of: now
            )
        }

        private static func dateTomorrow(
            at hour: Int,
            minute: Int,
            now: Date,
            calendar: Calendar
        ) -> Date? {
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else {
                return nil
            }
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: tomorrow)
        }
    }
#endif
