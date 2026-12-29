import AppKit
import CoreGraphics
import CurfewKit
import Foundation
import Observation
import OSLog
import SwiftUI

// The model owns the app's injected runtime graph. Splitting its stored state
// across extensions would make initialization order impossible to audit.
// swiftlint:disable file_length

/// Central `@MainActor` `@Observable` model for Curfew: holds all observable
/// state and drives the 1 Hz tick loop. Behaviour lives in `CurfewAppModel+*`.
@Observable
@MainActor
// swiftlint:disable:next type_body_length
final class CurfewAppModel: NSObject {
    // Extension-button hold duration before a request is consumed; also drives

    static let extensionConfirmationHoldSeconds: Double = 2

    /// Whether the first-launch Settings window should open automatically
    /// after boot. Set once by the settings store during init, then never
    /// again — re-invoking onboarding from Settings uses a different path.
    let shouldOpenSettingsOnLaunch: Bool

    /// Whether Curfew's icon shows in the menu bar. Local to this Mac.
    /// Saved by ``setMenuBarIconVisible(_:)``.
    var showsMenuBarIcon = true

    /// Runtime module flags. See ``FeatureFlags``.
    let featureFlags: FeatureFlags

    /// Plus license gate. Verifies the stored license key on startup and
    /// exposes `isPlusUnlocked` for all Plus-gated surfaces.
    let licenseGate: LicenseGate
    let licenseActivation: LicenseActivationController

    /// Pulls renewed subscription license keys from the license Worker. Used
    /// only for `.subscription` plans; lifetime keys never touch the network.
    let licenseRefresher = LicenseRefresher()

    /// Persisted user settings (schedule, budgets, notification preferences,
    /// warning intervals). Mutations trigger `handleSettingsMutation` via
    /// `didSet` so budget trackers stay in sync with user edits.
    var settings: CurfewSettings {
        didSet { handleSettingsMutation(from: oldValue) }
    }

    /// Appearance and optional Sunrise choices stay outside synchronized settings.
    var restAppearance: RestAppearancePreferences {
        didSet { handleRestAppearanceChange(from: oldValue) }
    }

    /// Optional Sunrise effects are composed separately from model initialization.
    let restRuntime = RestExperienceRuntime()

    /// Separate local consent keeps a stored schedule editable without
    /// allowing an unconfirmed Curfew Dev schedule to lock the Mac.
    var automaticScheduleEnabled: Bool
    var hasExplicitAutomaticScheduleConsent: Bool

    /// Latest evaluation from the enforcement engine. Replaced every tick.
    var state: CurfewEvaluation

    /// Cached clock value. Updated at the top of each tick so all downstream
    /// logic within one tick agrees on "now".
    var currentTime: Date = .init()

    /// Remaining weekly extensions. Mirror of `extensionTracker.remaining`
    /// lifted to `@Observable` so SwiftUI can observe it directly.
    var extensionsRemaining: Int

    /// Remaining weekly overrides. Mirror of `overrideTracker.remaining`.
    var overridesRemaining: Int

    /// Current lockout-screen encouragement message. Rotates once per
    /// `.working → .locked` transition via `EncouragementMessageCatalog`.
    var lockoutMessage: String

    /// Text the user is typing in the override reason box. Surfaced live so
    /// character-count UI (the "Convince Me" flow requires ≥50 chars) stays
    /// responsive to every keystroke.
    var overrideReasonDraft: String = ""

    /// Whether the override composer sheet is currently presented on the
    /// lockout screen.
    var isOverrideComposerVisible = false

    /// Tracks which section the main workspace window is showing so the
    /// Window ↔ Lockout morph runs only when `Today` sits underneath.
    var activeWorkspaceSection: MainWorkspaceSection = .today

    /// Time the current override request entered its cooling-off period.
    var overrideRequestedAt: Date?

    /// One-line status describing the auto-shutdown workflow (e.g. a
    /// countdown), or `nil` when no shutdown is pending.
    var shutdownStatusLine: String?

    /// Persisted log of granted overrides, newest last. Populated from the
    /// settings store at init and appended to whenever `confirmOverride()`
    /// succeeds.
    /// Set only via `appendOverrideEvent(_:)` (`+DisplayClock`).
    var overrideEvents: [OverrideEvent]

    /// MCP write requests waiting for user approval. Non-empty triggers the
    /// ``MCPConsentSheet`` on the front window. Entries are removed once the
    /// user approves or denies.
    var pendingMCPRequests: [MCPPendingRequest] = []

    /// Isolated Debug capture sessions never start system services or enforcement.
    let isDemoSession: Bool
    var settingsDestination: SettingsSection = .general

    /// Briefly true after a queued schedule change takes effect, so Schedule can
    /// confirm it (survives sidebar navigation; set via `flagScheduleChangeApplied()`).
    var scheduleChangeJustApplied = false
    @ObservationIgnored var scheduleAppliedDismissTask: Task<Void, Never>?

    /// Briefly true after Accessibility trust flips denied→granted (same
    /// ownership pattern as `scheduleChangeJustApplied`).
    var accessibilityJustGranted = false
    @ObservationIgnored var accessibilityGrantedDismissTask: Task<Void, Never>?

    var reflectionState: ReflectionRuntimeState

    /// Set by ``requestWorkspaceNavigation(to:)``; lets Getting Started drive
    /// the main window's sidebar selection. Cleared back to `nil` once handled.
    var requestedWorkspaceSection: MainWorkspaceSection?

    // MARK: - Collaborators

    // Kept at module-internal visibility (default `internal`) rather than
    // `private` so the extension files in `CurfewAppModel+*.swift` can
    // reach them. Swift requires this because extensions in separate files
    // cannot access the containing type's `private` storage.

    /// Read/write access to persisted settings + override event log.
    let settingsStore: CurfewSettingsStore
    let runtimeStateStore: EnforcementRuntimeStateStore
    let enforcementClock: () -> Date
    /// Notices a moved system clock; `nil` in demo sessions and tests.
    let wallClockWatch: WallClockWatch?
    var runtimePersistenceError: String?
    @ObservationIgnored var mcpGrantRecovery: MCPGrantRecoveryState

    /// Classifies proposed schedule changes as stricter / weaker / no-change
    /// to drive the anti-bypass cooldown rules.
    let policyEngine: SchedulePolicyEngine

    /// Pure function that turns (schedule, now, extensions, override) into a
    /// `CurfewEvaluation`. Injected for testability.
    let enforcementEngine: CurfewEnforcementEngine

    /// Delivers warning-stage user notifications and surfaces snooze taps
    /// back via `onSnoozeRequested`.
    let notificationManager: any WarningNotificationManaging

    /// Plays a subtle fallback chime late in the warning window when macOS
    /// notification banners are suppressed.
    let warningSoundPlayer: any WarningSoundPlaying

    /// Draws the current ``CurfewBeat`` over the desktop on every display.
    let curfewStage: CurfewStage
    /// The dusk notice's dismissals, which the beat reads.
    let stageRuntime = CurfewStageRuntime()

    /// CGEventTap installer that blocks bypass keyboard shortcuts during
    /// lockout (⌘⇥, ⌘Q, ⌘⌥Esc, …).
    let lockoutKeyInterceptor: any KeyboardShieldControlling

    /// AppleScript wrapper for auto-shutdown. Abstracted behind a protocol
    /// so tests can assert the sequence without telling the OS to power off.
    @ObservationIgnored var shutdownController: ShutdownControlling

    /// Respawn deterrent installed in `start()`, armed/disarmed on lockout.
    let respawnGuard: any RespawnGuardControlling
    let lockoutDeadlineStore: LockoutDeadlineStore
    let observedStatusPublisher: CurfewObservedStatusPublisher
    let observedStatusPublisherWasInjected: Bool
    /// Keeps the desktop widget in step with every tick. Nil while the widget
    /// is off. See ``mirrorWidgetState()``.
    @ObservationIgnored let widgetMirror: WidgetMirror?
    /// Abstraction over "activate + show Settings". Tests substitute a spy.
    let appRouter: AppRouting

    /// Watches the MCP request queue; paired with `mcpSocketServer` (Unix-socket fast path).
    let mcpRequestMonitor: MCPRequestMonitor
    let browserNativeRuntime: BrowserNativeRuntime
    /// Hides apps a running work block does not allow. Nil until `start()`,
    /// and never created in a demo or the unit-test host.
    @ObservationIgnored var workBlockAppEnforcer: WorkBlockAppEnforcer?
    @ObservationIgnored var workBlockBlockedPanel: WorkBlockBlockedPanel?
    @ObservationIgnored var workBlockCalendarTrigger: WorkBlockCalendarTrigger?
    @ObservationIgnored var workBlockEndpoint: WorkBlockEndpointServer?
    @ObservationIgnored var workBlockPluginHost: WorkBlockPluginHost?
    @ObservationIgnored var workBlockInboxTask: Task<Void, Never>?
    let taskBrowserEnforcement: TaskBrowserEnforcementController
    /// Unix-socket fast path for in-app MCP writes.
    let mcpSocketServer: MCPSocketServer

    /// Syncs settings to iCloud when `featureFlags.cloudSyncEnabled` and
    /// `licenseGate.isPlusUnlocked`. Dormant by default; started from
    /// lifecycle once both conditions are satisfied.
    let cloudKitSyncEngine: CloudKitSyncEngine

    /// Canonical coordinator whenever `settings.accountSync` is enrolled.
    /// Its API accepts authenticated domain events and encrypted outbound
    /// records only; CloudKit is stopped before this engine starts.
    let accountSyncEngine: AccountSyncEngine

    @ObservationIgnored var isApplyingRemoteSchedule = false
    @ObservationIgnored var wakeReleaseInFlight = false
    @ObservationIgnored var lastWakeReleaseAttemptAt: Date?

    var presenceRevision: UInt = 0
    var statusCredentialRevision: UInt = 0

    let accountWakeLedgerStore: AccountWakeLedgerStore
    var accountWakeLedger: AccountWakeLedger
    var accountRemoteOverride: AccountRemoteOverride?

    /// Reads today's calendar events for contextual display on the lockout
    /// screen and This Week view. Requires `featureFlags.calendarEnabled`
    /// and `licenseGate.isPlusUnlocked`. Never started in free tier.
    let calendarMonitor: CalendarMonitor

    /// Manages the `SMAppService`-registered privileged daemon and the
    /// main-app login item. Surfaces Install/Uninstall actions in
    /// Settings → Integrations when `featureFlags.privilegedHelperEnabled`.
    let privilegedHelperManager: PrivilegedHelperManager

    /// Polls CoreGraphics idle time each tick. Gives downstream surfaces
    /// (future warning-suppression, retrospective attribution) a single
    /// source of truth for "is the user actively using the machine?".
    let idleWatcher: IdleWatcher

    /// Seam over the macOS Accessibility-trust check, polled each tick. The
    /// production default reads the real `AXIsProcessTrusted()` (false on
    /// headless CI); inject ``FakeAccessibilityAuthorization``.
    let accessibilityAuthorization: AccessibilityAuthorizing

    /// Seam over `IsSecureEventInputEnabled()`, polled only while locked.
    let secureInputProbe: any SecureInputProbing

    /// Cross-device awareness, started with CloudKit sync when Pro is unlocked.
    /// Lazy; `@ObservationIgnored` since `@Observable` cannot wrap `lazy`.
    @ObservationIgnored lazy var deviceRegistry: DeviceRegistry = .init(idleWatcher: idleWatcher)

    /// Writes lifecycle / extension / override events to the activity log.
    /// Always non-nil; falls back to ``NullActivityRecording`` when the SQLite
    /// store can't be opened.
    let activityRecorder: any ActivityRecording

    /// Tracks weekly extension budget consumption. Rebuilt when the user
    /// edits their extension config. (Mirrored to observed `extensionsRemaining`.)
    @ObservationIgnored var extensionTracker: ExtensionBudgetTracker

    /// Tracks weekly override budget consumption. Rebuilt when the user
    /// edits their override config. (Mirrored to observed `overridesRemaining`.)
    @ObservationIgnored var overrideTracker: ExtensionBudgetTracker

    /// The 1 Hz repeating tick/display timer; managed by `+DisplayClock`.
    @ObservationIgnored var enforcementActivity: NSObjectProtocol?
    let backgroundServiceManager = BackgroundServiceManager()
    @ObservationIgnored let daemonUpgradeRecovery = DaemonUpgradeRecovery()
    let isBackgroundAcceptanceSession: Bool
    @ObservationIgnored var timer: Timer?
    @ObservationIgnored var lastScheduleRecordStamp: Date?
    @ObservationIgnored let flavor: CurfewFlavor
    @ObservationIgnored let externalPreferencesCoordinator: ExternalPreferencesCoordinator
    @ObservationIgnored var lastExternalPreferencesToken: String?

    /// `NSWorkspace` wake-observer tokens; registered in `+Reassertion`, removed in `deinit`.
    @ObservationIgnored var reassertionObservers: [NSObjectProtocol] = []

    /// App-activation observer for re-polling Accessibility trust; removed in `deinit`.
    @ObservationIgnored nonisolated(unsafe) var didBecomeActiveObserver: NSObjectProtocol?

    /// Per-instance runtime slots migrated off file-scoped globals.
    @ObservationIgnored let runtimeState = CurfewAppModelRuntimeState()

    /// Daily grant counters; reset in `handleDayRollover`.
    @ObservationIgnored var extensionMinutesGrantedToday = 0
    /// Snooze minutes granted today. Added to the deadline like extensions.
    @ObservationIgnored var snoozeMinutesGrantedToday = 0

    /// `YYYY-M-D` token for the last-seen calendar day so `tick()` can
    /// detect rollovers and day-granular views (`JournalView`, `ThisWeekView`)
    /// can re-evaluate on day boundaries without observing the 1 Hz clock.
    var currentDayToken = ""

    // Last-evaluated warning stage — drives widget timeline reloads on
    // sub-phase escalations (T-15 → T-5), not only phase transitions.

    /// The phase the armed `tick()` last acted on — distinct from `state.phase`,
    /// which the disarmed `displayTick()` may silently re-derive meanwhile.
    /// `tick()` diffs against this instead, so it can't miss a transition no
    /// matter how many disarmed re-derivations happened first. Advanced only
    /// at the end of `tick()`'s enforcement tail.
    @ObservationIgnored var lastEnforcedPhase: EnforcementPhase = .dayOff

    /// Working day whose end the lock path last checked, so the 1 Hz tick
    /// reads the activity log once per lock rather than every second.
    @ObservationIgnored var journalDayEndCheckedDay: Date?

    /// Warning stages fired today across every device on this iCloud
    /// account. Seeded from the `LockoutState` CKRecord; consulted by
    /// `WarningNotificationManager` to suppress cross-device duplicates.
    var warningStagesFiredToday: Set<String> = []
    /// Day token for which `warningStagesFiredToday` applies. Flipped
    /// on rollover so yesterday's warnings don't leak into today.
    @ObservationIgnored var warningStagesFiredDayToken: String = ""

    /// Whether the user has been idle past `idleWatcher.idleThresholdSeconds`.
    /// Mirrored from the watcher so observers need not reach into a
    /// non-`@Observable` collaborator.
    private(set) var isUserIdle = false

    /// Whether the app currently holds Accessibility trust. Seeded at init and
    /// re-polled each tick so a revoked permission shows without a relaunch.
    /// Set only via `setAccessibilityTrusted(_:)` (`+DisplayClock`).
    var isAccessibilityTrusted: Bool

    /// Live enforcement-health verdict folding Accessibility trust with the
    /// keyboard shield's tap state. Seeded at init and recomputed each tick to
    /// drive the badge.
    /// Set only via `setEnforcementHealth(_:)` (`+DisplayClock`).
    var enforcementHealth: EnforcementHealth

    /// Test seam for the keyboard shield's tap liveness. `nil` in production,
    /// where ``pollAndUpdateEnforcementHealth()`` reads the live
    /// `lockoutKeyInterceptor.isEnabled`; tests assign a closure instead.
    @ObservationIgnored var tapLivenessOverride: (() -> Bool)?

    /// A failed helper channel is rechecked at a bounded cadence by the
    /// display clock, without requiring the user to open Settings.
    @ObservationIgnored var lastHelperStatusProbeAt: Date?
    @ObservationIgnored var helperStatusProbeInFlight = false

    /// When non-nil, "Convince Me" override is active until this date —
    /// the engine continues returning `.working` until `now >= overrideUntil`.
    @ObservationIgnored var overrideUntil: Date?

    /// Value-typed state machine driving auto-shutdown after lockout begins.
    /// See ``ShutdownWorkflow``.
    @ObservationIgnored var shutdownWorkflow = ShutdownWorkflow()

    /// Protected-work leases + break-glass record; replaced in wiring tests.
    var protectedWork = ProtectedWorkStores()

    /// Coordinator-bounded release mirrored for the privileged daemon without
    /// overwriting the user's independent emergency break-glass record.
    var remoteOverrideReleaseStore = BreakGlassStore(
        recordURL: SharedPaths.remoteOverrideRelease
    )

    /// The event identifier of the calendar event for which we've already
    /// delivered a "meeting near curfew" extension prompt today. Reset to
    /// `nil` on day rollover so the next day's events get their own prompt.
    @ObservationIgnored var curfewOverlapPromptFiredForEventID: String?

    /// Last local send/arm time, used to avoid one XPC connection per tick.
    @ObservationIgnored var lastPrivilegedHeartbeatAt: Date?
    @ObservationIgnored var lastPrivilegedHeartbeatObservationAt: Date?
    // Whether enforcement is armed (the full `tick()` runs); guards `start()`

    var started = false

    // The initializer assigns the complete injected runtime graph before
    // subscriptions start. Extracting partial initialization would obscure
    // which dependencies exist when the first tick runs.
    // swiftlint:disable function_body_length
    /// Production / test-friendly designated initialiser; every other
    /// initialiser delegates here. Collaborators are injected so tests can
    /// substitute fakes. Observable state is assigned before `super.init()`.
    init(
        settingsStore: CurfewSettingsStore,
        appRouter: AppRouting,
        flavor: CurfewFlavor = .current,
        isDemoSession: Bool = false,
        featureFlags: FeatureFlags? = nil,
        activityRecorder: any ActivityRecording,
        reflectionState: ReflectionRuntimeState? = nil,
        notificationManager: (any WarningNotificationManaging)? = nil,
        warningSoundPlayer: (any WarningSoundPlaying)? = nil,
        mcpRequestMonitor: MCPRequestMonitor? = nil,
        mcpRequestQueueStore: MCPRequestQueueStore? = nil,
        licenseGate: LicenseGate? = nil,
        cloudKitSyncEngine: CloudKitSyncEngine? = nil,
        accountSyncEngine: AccountSyncEngine? = nil,
        calendarMonitor: CalendarMonitor? = nil,
        privilegedHelperManager: PrivilegedHelperManager? = nil,
        idleWatcher: IdleWatcher? = nil,
        respawnGuard: (any RespawnGuardControlling)? = nil,
        lockoutDeadlineStore: LockoutDeadlineStore? = nil,
        accountWakeLedgerStore: AccountWakeLedgerStore = AccountWakeLedgerStore(),
        accessibilityAuthorization: AccessibilityAuthorizing? = nil,
        browserNativeRuntime: BrowserNativeRuntime? = nil,
        keyboardShield: (any KeyboardShieldControlling)? = nil,
        secureInputProbe: (any SecureInputProbing)? = nil,
        observedStatusPublisher: CurfewObservedStatusPublisher? = nil,
        runtimeStateStore: EnforcementRuntimeStateStore = EnforcementRuntimeStateStore(),
        runtimeNow: Date = Date(),
        enforcementClock: @escaping () -> Date = Date.init,
        wallClockSource: WallClockSource? = nil,
        backgroundAcceptance: Bool = false,
        shutdownController: (any ShutdownControlling)? = nil,
        widgetMirrorSink: (any WidgetMirrorSink)? = nil,
        externalPreferencesCoordinator: ExternalPreferencesCoordinator =
            ExternalPreferencesCoordinator()
    ) {
        let isolatedDemo = Self.permitsDemoIsolation(isDemoSession)
        self.isDemoSession = isolatedDemo
        self.isBackgroundAcceptanceSession = self.isDemoSession && backgroundAcceptance
        self.flavor = flavor
        self.externalPreferencesCoordinator = externalPreferencesCoordinator
        self.settingsStore = settingsStore
        let restAppearanceStore = RestAppearancePreferencesStore(
            defaults: settingsStore
                .storageDefaults
        )
        self.restAppearance = restAppearanceStore.load()
        self.runtimeStateStore = runtimeStateStore
        let queue = mcpRequestQueueStore ?? Self.queueStore(forDemo: isolatedDemo)
        self.enforcementClock = enforcementClock
        self.wallClockWatch = Self.makeWallClockWatch(
            wallClockSource, isDemo: isolatedDemo, defaults: settingsStore.storageDefaults
        )
        self.policyEngine = SchedulePolicyEngine()
        // Follows a time zone change, so the lock and the Sunrise wake agree.
        self.enforcementEngine = CurfewEnforcementEngine(calendar: .autoupdatingCurrent)
        if let notificationManager {
            self.notificationManager = notificationManager
        } else if RuntimeEnvironment.isUnitTestHost {
            self.notificationManager = NoOpWarningNotificationManager()
        } else {
            self.notificationManager = WarningNotificationManager()
        }
        if let warningSoundPlayer {
            self.warningSoundPlayer = warningSoundPlayer
        } else if RuntimeEnvironment.isUnitTestHost {
            self.warningSoundPlayer = NoOpWarningSoundPlayer()
        } else {
            self.warningSoundPlayer = SystemWarningSoundPlayer()
        }
        self.curfewStage = CurfewStage()
        self.lockoutKeyInterceptor = keyboardShield ?? Self
            .defaultKeyboardShield(accessibilityAuthorization)
        self.shutdownController = shutdownController ?? SystemShutdownController()
        self.appRouter = appRouter
        self.featureFlags = featureFlags ?? .default
        self.activityRecorder = activityRecorder
        self.reflectionState = reflectionState ?? ReflectionRuntimeState()
        self.mcpRequestMonitor = mcpRequestMonitor ?? MCPRequestMonitor()
        let browserRuntime = browserNativeRuntime ?? BrowserNativeRuntime()
        self.browserNativeRuntime = browserRuntime
        self.taskBrowserEnforcement = TaskBrowserEnforcementController(
            runtime: browserRuntime,
            settingsStore: BrowserIntegrationSettingsStore(defaults: settingsStore.storageDefaults),
            now: browserRuntime.statusClock
        )
        self.mcpSocketServer = MCPSocketServer()
        self.licenseGate = licenseGate ?? LicenseGate()
        self.licenseActivation = LicenseActivationController(gate: self.licenseGate)
        self.cloudKitSyncEngine = cloudKitSyncEngine ?? CloudKitSyncEngine()
        self.accountSyncEngine = accountSyncEngine ?? AccountSyncEngine()
        self.calendarMonitor = calendarMonitor ?? CalendarMonitor()
        self.privilegedHelperManager = privilegedHelperManager ?? PrivilegedHelperManager()
        self.idleWatcher = idleWatcher ?? IdleWatcher(source: CGEventSourceIdleSource())
        self.respawnGuard = respawnGuard ?? NoOpRespawnGuard()
        self.lockoutDeadlineStore = lockoutDeadlineStore ?? LockoutDeadlineStore()
        self.observedStatusPublisher = observedStatusPublisher ?? CurfewObservedStatusPublisher(
            isWriterAlive: { pid in
                NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ==
                    Bundle.main.bundleIdentifier
            }
        )
        self.observedStatusPublisherWasInjected = observedStatusPublisher != nil
        self.widgetMirror = Self.makeWidgetMirror(
            sink: widgetMirrorSink,
            widgetEnabled: self.featureFlags.widgetKitEnabled,
            isDemo: isolatedDemo
        )
        self.accountWakeLedgerStore = accountWakeLedgerStore
        self.accountWakeLedger = accountWakeLedgerStore.load() ?? AccountWakeLedger()
        self.accountRemoteOverride = nil
        self
            .accessibilityAuthorization = accessibilityAuthorization ??
            SystemAccessibilityAuthorization()
        self.secureInputProbe = secureInputProbe ?? (
            RuntimeEnvironment.isUnitTestHost
                ? StubSecureInputProbe(enabled: false)
                : CarbonSecureInputProbe()
        )

        let (loadedSettings, error) = Self.loadSchedule(settingsStore, queue)
        self.settings = loadedSettings
        settingsStore.migrateMissingDevelopmentScheduleConsentIfNeeded(
            hasCompletedInitialSetup: loadedSettings.hasCompletedInitialSetup,
            flavor: flavor
        )
        let savedScheduleConsent = settingsStore.loadAutomaticScheduleConsent()
        let resolvedScheduleConsent = AutomaticScheduleConsentPolicy.isEnabled(
            savedConsent: savedScheduleConsent,
            hasCompletedInitialSetup: loadedSettings.hasCompletedInitialSetup,
            flavor: flavor
        )
        self.hasExplicitAutomaticScheduleConsent = savedScheduleConsent != nil &&
            !settingsStore.wasAutomaticScheduleConsentMigrated()
        self.automaticScheduleEnabled = resolvedScheduleConsent
        // Setup reopens on every launch until it is completed and walked
        // through to the end.
        self.shouldOpenSettingsOnLaunch = !loadedSettings.hasCompletedInitialSetup
            || SetupProgressStore(defaults: settingsStore.storageDefaults).load()?
            .isUnfinishedAfterCommit == true
        self.showsMenuBarIcon = settingsStore.storageDefaults
            .object(forKey: Self.menuBarIconKey) as? Bool ?? true
        let loadedEvents = settingsStore.loadOverrideEvents()
        self.overrideEvents = loadedEvents

        let runtime = Self.restoreRuntimeState(
            settings: loadedSettings, store: runtimeStateStore,
            overrides: loadedEvents, recorder: activityRecorder, now: runtimeNow,
            queue: queue
        )
        self.runtimePersistenceError = runtime.error
        self.mcpGrantRecovery = .init(queue: queue, state: runtime.state, scheduleError: error)
        self.extensionTracker = runtime.extensionTracker
        self.overrideTracker = runtime.overrideTracker

        self.currentTime = runtimeNow
        let initialDayToken = Self.dayToken(for: runtimeNow)
        self.currentDayToken = initialDayToken
        if runtime.state.dayToken == initialDayToken {
            self.extensionMinutesGrantedToday = runtime.state.extensionMinutes
            self.snoozeMinutesGrantedToday = runtime.state.snoozeMinutes
        }
        self.overrideUntil = Self.recordedOverrideUntil(
            runtime.state.overrideUntil, overrides: loadedEvents, settings: loadedSettings
        )
        self.state = Self.initialEvaluation(
            settings: loadedSettings,
            automaticScheduleEnabled: resolvedScheduleConsent,
            now: runtimeNow,
            enforcementEngine: enforcementEngine,
            extensionMinutes: extensionMinutesGrantedToday + snoozeMinutesGrantedToday,
            overrideUntil: overrideUntil
        )
        self.extensionsRemaining = extensionTracker.remaining
        self.overridesRemaining = overrideTracker.remaining
        self.lockoutMessage = EncouragementMessageCatalog.next(after: nil)
        self.isUserIdle = self.idleWatcher.isIdle
        let seededTrust = self.accessibilityAuthorization.isTrusted()
        self.isAccessibilityTrusted = seededTrust
        self.enforcementHealth = Self.resolvedSeededHealth(
            trusted: seededTrust, tapEnabled: lockoutKeyInterceptor.isEnabled,
            flags: self.featureFlags, helper: self.privilegedHelperManager
        )
        super.init()
        self.lastEnforcedPhase = state.phase
        persistRuntimeState()
        completeInitialization()
    }

    // swiftlint:enable function_body_length

    /// Observation requires the NSObject override on the class itself.
    override convenience init() {
        self.init(launchSettingsStore: Self.defaultSettingsStore())
    }

    deinit {
        timer?.invalidate()
        if let enforcementActivity {
            ProcessInfo.processInfo.endActivity(enforcementActivity)
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in reassertionObservers {
            workspaceCenter.removeObserver(observer)
        }
        if let observer = didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

@MainActor
extension CurfewAppModel {
    /// Overrides the mirrored idle flag for the idle watcher and deterministic tests.
    func setIdleState(_ idle: Bool) {
        isUserIdle = idle
    }
}
