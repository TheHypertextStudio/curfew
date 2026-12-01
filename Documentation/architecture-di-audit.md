# Dependency Injection and Architecture Audit

## Executive summary

Curfew separates its pure domain rules inside `CurfewKit` cleanly, while its application composition root has collapsed into a 5,679-line God Object inside `CurfewAppModel` across 32 files (33 with `DemoLaunch.swift`). `CurfewAppModel` holds 87 stored properties, accepts 22 initializer parameters, orchestrates 16 distinct subsystems, and spills 10 mutable variables into file-scoped globals to stay under SwiftLint's file-length cap. Alongside constructor injection, the app mixes inline concrete construction, 22 runtime `RuntimeEnvironment.isUnitTestHost` branches across 17 production files, 26 `#if DEBUG` blocks, 13 static I/O enum namespaces, and both `@Observable` (`Observation`) and `ObservableObject` (`Combine`) state graphs. Replacing this graph with a flat `AppContainer` (`Live`, `Test`, `Demo`), independent single-responsibility `@MainActor @Observable` modules, and explicit system protocols removes test-only branches from production code and keeps each feature independently testable without inventing mid-tier wrapper coordinators.

## Current system and cross-process topology

Curfew runs across six executables and extensions: `Curfew.app`, `CurfewWidget` (plus `CurfewControlWidget`), the LaunchDaemon `curfew-daemon`, the MCP server `curfew-mcp`, the CLI `curfew-ctl`, and the Chrome native-messaging host `studio.hypertext.curfew.browser`. `CurfewKit` serves as the shared SwiftPM library imported by every binary.

```mermaid
flowchart LR
    App["Curfew.app (MainActor @Observable UI and Daemon Host)"]
    Widget["CurfewWidget and CurfewControlWidget (WidgetKit)"]
    Daemon["curfew-daemon (Root LaunchDaemon)"]
    MCP["curfew-mcp (stdio or 127.0.0.1:9847 HTTP)"]
    CTL["curfew-ctl (ArgumentParser CLI)"]
    Browser["studio.hypertext.curfew.browser (Chrome Native Host)"]

    XPC["Mach XPC Service (CurfewDaemonXPCProtocol)"]
    AppGroup["App Group JSON (widget-settings, widget-enforcement, lockout-deadline)"]
    UserDefaults["UserDefaults Suite (Schedules, Overrides, License, Browser Settings)"]
    SQLite["User App Support SQLite (activity.sqlite3, reflections.sqlite3)"]
    MCPQueue["MCP Queue JSON + flock (mcp-requests.json)"]
    BrowserQueue["Browser Queue JSON + flock (browser/requests, policy, heartbeat)"]
    RootSupport["Root App Support (lockout-deadline, remote-command-results)"]
    Keychain["Keychain Services (Account E2EE, Docket OAuth, Assertion Secret)"]
    CloudKit["CloudKit Private DB (Legacy Sync and Device Registry)"]
    SyncAPI["Cloudflare Sync Coordinator and Docket / Athena APIs"]

    App -->|arms and heartbeats| XPC
    XPC -->|verifies signing and enforces| Daemon
    App -->|writes snapshots| AppGroup
    AppGroup -->|reads snapshots| Widget
    App -->|reads SQLite directly| SQLite
    SQLite -->|reads activity rollups| Widget
    App <-->|reads and writes| UserDefaults
    MCP -->|reads| UserDefaults
    MCP -->|reads| SQLite
    CTL -->|reads| UserDefaults
    CTL -->|reads| SQLite
    MCP -->|appends signed requests| MCPQueue
    CTL -->|appends override requests| MCPQueue
    MCPQueue -->|DispatchSource polls| App
    Browser <-->|reads policy, writes requests| BrowserQueue
    BrowserQueue <-->|DispatchSource and 5s poll| App
    Daemon <-->|shadow deadline and results| RootSupport
    RootSupport -->|reads results, writes acks| App
    App <-->|stores OAuth and E2EE keys| Keychain
    App <-->|legacy Plus sync| CloudKit
    App <-->|WebSocket, REST, OAuth| SyncAPI
    Daemon -->|fetches JWKS| SyncAPI
```

Two cross-process details require attention:

- `CurfewWidget` reads `SharedPaths.activityDatabase` directly inside `weeklyRollup(at:)` in addition to consuming App Group snapshots (`widget-settings.json` and `widget-enforcement.json`).
- `MCPSocketServer` and `MCPSocketClient` represent an unimplemented Unix-socket transport (`mcp.sock`); all writes still fall through directly to `MCPRequestQueue.append` under POSIX `flock`.

## Current DI graph and coupling in Curfew.app

`CurfewApp` creates `CurfewAppModel` and `CurfewUpdater` as `@State` roots inside `CurfewApp.init()`, attaches `AppDelegate` via `@NSApplicationDelegateAdaptor`, and defers initial boot (`AuditLog.bootstrap(stream: .app)`, `beginDisplayClock()`, `start()`) into a `DispatchQueue.main.async` block invoking `AppCoordinator`. However, not every controller flows from `CurfewApp` down through `CurfewAppModel`.

```mermaid
flowchart TD
    CurfewApp["CurfewApp (@main SwiftUI Entry)"]
    AppCoord["AppCoordinator (Dispatched via DispatchQueue.main.async)"]
    Model["CurfewAppModel (5,679 LOC, 87 properties, 22 init args, 16 subsystems)"]
    Globals["10 File-Scoped Mutable Globals (auditLogOverrides, todayActivityCaches, presenceRuntimes)"]
    Singletons["Singletons (AuditLog.shared, DisplayActivityState.shared, AccountOAuthCallbackRouter.shared)"]
    StaticIO["Static I/O Enums (SharedPaths, MCPRequestQueue, EnforcementOwnership, UninstallCoordinator)"]
    SettingsView["SettingsView (@StateObject AccountEnrollmentController)"]
    SundownSky["SundownSky (Reads DisplayActivityState.shared directly)"]
    UIViews["Other SwiftUI Views (JournalView, LicenseView, SyncPanel, GettingStartedView)"]
    SysGlobals["System Singletons (102 Date() calls, 65 FileManager.default calls, Calendar.current)"]

    CurfewApp -->|owns @State| Model
    CurfewApp -->|defers launch| AppCoord
    AppCoord -->|calls start and bootstrap| Model
    Model -->|reads and mutates| Globals
    Model -->|reads| Singletons
    Model -->|calls static methods| StaticIO
    Model -->|uses directly| SysGlobals
    SettingsView -->|bypasses CurfewAppModel| SettingsView
    SettingsView -->|calls ClaudeDesktopRegistration and ProcessInfo| StaticIO
    SundownSky -->|reads singleton directly| Singletons
    UIViews -->|call NSWorkspace, NSPasteboard, endpoints, Calendar.current| SysGlobals
```

### Verified DI and layering findings

1. **Overloaded `CurfewAppModel` composition:** `CurfewAppModel.swift` declares 87 stored properties (61 tracked by `@Observable`, 26 `@ObservationIgnored` including `lazy var deviceRegistry`) across 32 extension files (`5,679` LOC) plus `DemoLaunch.swift`. Designated `init(...)` accepts 22 parameters, yet still instantiates `LicenseRefresher`, `SchedulePolicyEngine`, `CurfewEnforcementEngine`, `OverlayCoordinator`, `SystemShutdownController` (typed as `ShutdownControlling` protocol but hardcoded inline), `TaskBrowserEnforcementController`, `MCPSocketServer`, `LicenseActivationController`, `ShutdownWorkflow`, `ProtectedWorkStores`, and `BreakGlassStore` inline, then builds `CloudKitDeviceStore`, `PresenceMonitor`, `VisionCameraPresenceSensor`, and `DeviceStatusReporter` outside `init` inside `completeInitialization`, `reconcilePlusGatedModules`, and lazy runtime factories.
2. **File-scoped mutable globals escaping SwiftLint:** Because `CurfewAppModel.swift` reached SwiftLint's `file_length` limit, extensions store 10 process-global mutable variables (`auditLogOverrides`, `lastLegacyHeartbeatAt`, `standingByOwner`, `ownershipNeedsUnlockedReleaseCheck`, `todayActivityCaches`, `presenceRuntimes`, `presenceSensorOverrides`, `statusReportingRuntimes`, `statusTransportOverrides`, `statusSecretStoreOverrides`). Note that `auditLogOverrides` (`CurfewAppModel+Audit.swift:13`) has no `weak var owner` guard and entries are never pruned when test models deallocate.
3. **Test-environment logic inside production binaries:** Production code contains 22 `RuntimeEnvironment.isUnitTestHost` branches across 17 files (`CurfewApp.swift`, `DisplayActivityState.swift`, `OverlayCoordinator.swift`, `LockoutKeyInterceptor.swift`, `WarningNotificationManager.swift`, `MCPRequestMonitor.swift`, `MCPSocketServer.swift`, `BrowserNativeRuntime.swift`, `AccessibilityAuthorization.swift`, `CalendarEventSource.swift`, `CameraPresenceSensor.swift`, and six `CurfewAppModel` extensions), plus 26 `#if DEBUG` blocks across 17 files and 4 explicit `*ForTesting()` / `seedState` hooks on production types.
4. **Five competing DI mechanisms:** Callers mix protocol constructor injection (`AppRouting`, `ActivityRecording`, `KeyboardShieldControlling`, `AccessibilityAuthorizing`, `RespawnGuardControlling`), concrete type injection (`OverlayCoordinator`, `CalendarMonitor`, `CloudKitSyncEngine`, `IdleWatcher`), mutable closure overrides (`tapLivenessOverride`, `auditLogOverride`, `presenceSensorOverride`), runtime environment branching, and global static singletons (`AuditLog.shared`, `DisplayActivityState.shared`, `AccountOAuthCallbackRouter.shared`, `KeychainDeviceAssertionSecretStore.shared`).
5. **Mixed `@Observable` and `ObservableObject` state graphs:** `CurfewAppModel`, `CurfewUpdater`, `DisplayActivityState`, `PrivilegedHelperManager`, `CalendarMonitor`, `CloudKitSyncEngine`, `DeviceRegistry`, `LicenseActivationController`, and `LicenseGate` use `@Observable`, whereas `AccountEnrollmentController` (6 `@Published`), `AccountSyncEngine` (1 `@Published`), and `TaskBrowserEnforcementController` (3 `@Published`) still use `ObservableObject`. `SettingsView` creates `AccountEnrollmentController` via `@StateObject` independently of `CurfewAppModel` and uses an `NSViewRepresentable` helper (`SettingsWindowReader`) to push an `NSWindow` reference down from the view layer.
6. **UI views calling system and filesystem APIs:** `SettingsView`, `SettingsView+UninstallPanel`, `SettingsView+ClaudeDesktopButton`, `SettingsView+InfoPanels`, `SettingsView+SyncPanel`, `SettingsView+AboutPanel`, `JournalView`, `LicenseView`, `SundownSky`, and `GettingStartedView` call `NSWorkspace.shared`, `NSPasteboard.general`, `UninstallCoordinator`, `ClaudeDesktopRegistration`, `CurfewFlavor.current`, `CurfewServiceEndpoints.current`, `ProcessInfo.processInfo.environment`, `DisplayActivityState.shared`, and `Calendar.current` directly instead of reading injected view actions or environment dependencies.
7. **Unwrapped clocks, paths, and static I/O namespaces:** Across `Curfew/`, `CurfewKit/Sources/`, and `CurfewWidget/`, `Date()` is called directly 102 times across 51 files (versus 4 types taking `now: () -> Date`), `FileManager.default` appears 65 times across 30 files, `Calendar.current` appears 29 times across 17 files, and `SharedPaths` calls `geteuid()`, `stat("/dev/console")`, `getpwuid()`, and `preconditionFailure` on failed `UserDefaults(suiteName:)`. Thirteen static-only enums (`MCPRequestQueue`, `MCPRequestSigner`, `MCPSocketClient`, `EnforcementOwnership`, `UninstallCoordinator`, `ClaudeDesktopRegistration`, `BrowserNativeFiles`, `BrowserNativeInstallation`, etc.) block isolated unit testing without real disk state.

## Proposed clean target architecture

Do not split one God Object into two or three smaller composite managers. Any coordinator whose name needs `"And"` or whose members fail independently signals a missing split:

- An integrations wrapper (`LicenseGate`, `CurfewUpdater`, `MCPRequestMonitor`, `TaskBrowserEnforcementController`, `CalendarMonitor`, `PresenceMonitor`) bundles modules that share neither state nor lifecycles.
- A sync wrapper (`AccountEnrollmentController`, `AccountSyncEngine`, `DeviceStatusReporter`, `CloudKitSyncEngine`, `DeviceRegistry`) mixes interactive OAuth enrollment UI, long-lived WebSocket sync, one-way telemetry, and legacy iCloud records.
- A combined schedule/history store forces schedule edits and reflection prompts through one state object.

Instead, `AppContainer` (`Live`, `Test`, `Demo` composition factories) constructs single-responsibility `@MainActor @Observable` sibling modules once at startup, injects explicit system services, and connects modules with narrow callbacks rather than wrapper coordinators.

```mermaid
flowchart TD
    Entry["CurfewApp / Demo / Test Composition Root"]
    Container["AppContainer (Live, Test, Demo Graphs)"]

    subgraph Core["Core App Stores"]
        EnfStore["EnforcementStore (Tick, Eval, Lockout, Overlays, KeyShield)"]
        SchedStore["ScheduleStore (WeeklySchedule, Budgets, Consent)"]
        ActStore["ActivityHistoryStore (Rollups, Today Cache)"]
        RefStore["ReflectionJournalStore (Morning/Evening Gates, Prompts)"]
        NavStore["AppNavigationStore (Routing, Sheets, DisplayActivityState)"]
        HelperMgr["PrivilegedHelperManager (SMAppService, Daemon Health)"]
    end

    subgraph Sync["Account, Sync, and Telemetry Modules"]
        Enroll["AccountEnrollmentController (OAuth and Key Setup)"]
        SyncEng["AccountSyncEngine (WebSocket and Remote Overrides)"]
        Telemetry["DeviceStatusReporter (Outbound Phase Status)"]
        CKSync["CloudKitSyncEngine (Legacy Sync and Warnings)"]
        DevReg["DeviceRegistry (IdleWatcher and Heartbeats)"]
    end

    subgraph Features["Standalone Feature Modules"]
        License["LicenseGate (Plus Entitlement State)"]
        Updater["CurfewUpdater (Sparkle Updates)"]
        MCPStore["MCPConsentStore (Pending Queue and Approvals)"]
        BrowserCtrl["TaskBrowserEnforcementController (Docket and Chrome Policy)"]
        CalMon["CalendarMonitor (EventKit Schedule Overlap)"]
        PresMon["PresenceMonitor (HID + Camera Fusion)"]
    end

    subgraph Sys["Injected System Services"]
        SysClock["Clock & Calendar"]
        SysIO["StoragePaths & Repositories (Activity, Reflection, Settings, Audit, MCPQueue)"]
        SysOS["OS Adapters (Workspace, Clipboard, Notifications, Shutdown, XPC)"]
    end

    UI["SwiftUI Views (@Environment Focused Modules Only)"]

    Entry --> Container
    Container --> Core
    Container --> Sync
    Container --> Features

    License -->|gates Plus features| Sync
    License -->|gates Plus features| CalMon
    License -->|gates Plus features| PresMon
    Enroll -->|readiness starts and retires CloudKit| SyncEng
    Enroll -->|retires legacy sync| CKSync
    EnfStore -->|phase transitions| ActStore
    EnfStore -->|phase transitions| RefStore
    EnfStore -->|phase transitions| Telemetry
    EnfStore -->|daemon arm and heartbeat| HelperMgr
    MCPStore -->|narrow EnforcementActionPerforming| EnfStore

    Core --> Sys
    Sync --> Sys
    Features --> Sys

    UI -->|reads @Environment| Core
    UI -->|reads @Environment| Sync
    UI -->|reads @Environment| Features
```

### Boundaries of the flat module graph

1. **`AppContainer` (`Live`, `Test`, `Demo`):** Moves all `RuntimeEnvironment.isUnitTestHost` and `#if DEBUG` wiring decisions to app launch (`CurfewApp`) and test helpers. `AppContainer` wires explicit cross-module edges (license gating, account cutover from `CloudKitSyncEngine` to `AccountSyncEngine`, and `EnforcementStore` phase outputs to `ActivityHistoryStore`, `ReflectionJournalStore`, `DeviceStatusReporter`, and `PrivilegedDaemonRPCControlling`) without inserting middle-tier aggregator classes.
2. **Core app stores:**
   - `EnforcementStore`: Runs the 1 Hz tick, `CurfewEnforcementEngine`, `OverlayCoordinator`, `KeyboardShieldControlling`, `RespawnGuardControlling`, `ShutdownControlling`, `EnforcementOwnership`, and durable lockout state.
   - `ScheduleStore`: Owns `CurfewSettingsStore`, `WeeklySchedule`, schedule edit cooldowns, and extension/override budgets.
   - `ActivityHistoryStore`: Owns `ActivityStore` queries, `.hours`-mode day caching, and weekly rollup memoization keyed on `currentDayToken`.
   - `ReflectionJournalStore`: Owns morning/evening reflection gate triggers, configured prompts, and memoized `ReflectionStore` queries.
   - `AppNavigationStore`: Owns window routing (`AppRouting`), settings destinations, modal sheets, `DisplayActivityState`, and lightweight menu-bar/status projections.
   - `PrivilegedHelperManager`: Owns `SMAppService` registration, daemon health probes, and helper repair, exposing `PrivilegedDaemonRPCControlling` to `EnforcementStore`.
3. **Sync and account siblings:** `AccountEnrollmentController` (lifted out of `SettingsView`), `AccountSyncEngine`, `DeviceStatusReporter`, `CloudKitSyncEngine`, and `DeviceRegistry` stay separate so OAuth onboarding, outbound telemetry, and legacy CloudKit cutover each fail and test independently.
4. **Standalone feature modules:** `LicenseGate`, `CurfewUpdater`, `MCPConsentStore` (acting on `EnforcementStore` via a narrow `EnforcementActionPerforming` protocol), `TaskBrowserEnforcementController`, `CalendarMonitor`, and `PresenceMonitor` connect to SwiftUI directly via `@Environment` and receive only the narrow system/storage protocols they need.
5. **Parameterized `CurfewKit` repositories and CLI `ToolContext`:** Converts static I/O enums (`MCPRequestQueue`, `MCPRequestSigner`, `EnforcementOwnership`, `ClaudeDesktopRegistration`, `UninstallCoordinator`, `AuditLog.shared`) into instance types injected with `StoragePaths`, `Clock`, and `AuditLogging`. Each executable (`curfew-daemon`, `curfew-mcp`, `curfew-ctl`, `studio.hypertext.curfew.browser`) builds one `ToolContext` in `main` instead of calling `SharedPaths`, `AuditLog.shared`, and `Date()` inside leaf handlers.

## Phased refactoring roadmap

Breaking the migration into five small PRs keeps existing behavior and test coverage green at every step.

```mermaid
flowchart LR
    P1["Phase 1: Remove 10 globals and 22 isUnitTestHost checks"]
    P2["Phase 2: Unify @Observable and lift Settings controllers"]
    P3["Phase 3: Inject Clock, StoragePaths, and I/O protocols"]
    P4["Phase 4: Split CurfewAppModel into flat sibling modules behind AppContainer"]
    P5["Phase 5: Decouple SwiftUI views and unify CLI ToolContext"]

    P1 --> P2 --> P3 --> P4 --> P5
```

1. **Phase 1 — Remove file-scoped globals and runtime test-host checks:** Move the 10 file-scoped dictionaries/flags onto instance storage inside a small internal state holder (`CurfewAppModelRuntimeState`), eliminating memory-reuse collisions across tests. Replace the 22 `RuntimeEnvironment.isUnitTestHost` branches by passing explicit live vs. no-op collaborators (`NoOpDisplayActivityState`, `NoOpOverlayCoordinator`, `NoOpBrowserRuntime`, `NoOpAuditLog`) from `CurfewAppModel`'s test and production composition roots.
2. **Phase 2 — Unify on `@Observable` and lift view-owned controllers:** Migrate `AccountEnrollmentController`, `AccountSyncEngine`, and `TaskBrowserEnforcementController` from `ObservableObject` / `@Published` to `@Observable`, deleting `@ObservationIgnored var cancellables` bridging residue. Hoist `AccountEnrollmentController` ownership out of `SettingsView` (`@StateObject`) into the app composition root and pass window presentation through a `WindowPresenting` protocol instead of `SettingsWindowReader`.
3. **Phase 3 — Wrap static I/O enums and inject `Clock` + `StoragePaths`:** Introduce `typealias Clock = @Sendable () -> Date` (defaulting to `Date.init` in `Live` containers), `StoragePaths`, `AuditLogging` (replacing `AuditLog.shared` with an explicit instance), `WorkspaceControlling`, and `ClipboardControlling`. Convert `MCPRequestQueue`, `ClaudeDesktopRegistration`, `UninstallCoordinator`, and `EnforcementOwnership` into instance types backed by `StoragePaths` and `FileManager`.
4. **Phase 4 — Split `CurfewAppModel` into flat sibling modules behind `AppContainer`:** Extract `ScheduleStore`, `ActivityHistoryStore`, `ReflectionJournalStore`, `MCPConsentStore`, `AppNavigationStore`, and `EnforcementStore` one boundary at a time while keeping `AccountEnrollmentController`, `AccountSyncEngine`, `DeviceStatusReporter`, `CloudKitSyncEngine`, `DeviceRegistry`, `LicenseGate`, `CurfewUpdater`, `TaskBrowserEnforcementController`, `CalendarMonitor`, and `PresenceMonitor` as direct siblings inside `AppContainer`.
5. **Phase 5 — Decouple `Curfew/UI` and unify CLI/Daemon containers:** Remove all direct `NSWorkspace.shared`, `NSPasteboard.general`, `CurfewFlavor.current`, `CurfewServiceEndpoints.current`, `ProcessInfo`, and `Calendar.current` calls from `Curfew/UI/`, and wire `curfew-daemon`, `curfew-mcp`, `curfew-ctl`, and `curfew-browser` through explicit per-process `ToolContext` structs.
