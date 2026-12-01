# WindowServer Sleep Crash Root Cause and Performance Audit

## Summary

Curfew caused macOS `WindowServer` watchdog timeouts (bug type `409`) after sleep/wake cycles because `OverlayCoordinator` replaced each overlay window's `NSHostingView` root view once per second during warning, lockout, timer, and daybreak states. AppKit's text-input dwelling subsystem leaked `NSCampoLightweightUIHostWindow` instances inside `Curfew`, growing resident/virtual footprint toward 28.33 GB at roughly 4.2 MB/s, so waking from sleep forced `Curfew` to drain accumulated AppKit windows and forced `WindowServer` to tear down tens of thousands of `CGXWindow` and `CAContext` objects synchronously on `ws_main_thread` past its 40-second watchdog limit.

In addition to fixing the overlay reconciliation loop and pausing `SundownSky` rendering during display sleep, this audit resolves main-thread 1 Hz I/O, redundant process/security polling, SwiftUI 1 Hz view invalidation, `URLSession`/`CFMachPort`/timer/capture leaks, and redundant daemon/MCP disk writes across `Curfew` and `CurfewKit`.

## Root cause of the WindowServer crash

Diagnostic logs recorded on December 1, 2026 (`Curfew_2026-12-01-083319_WillieMac.hang` and `WindowServer_2026-12-01-083342_WillieMac.userspace_watchdog_timeout.spin`) show a reproducible causal chain between Curfew's 1 Hz enforcement timer and `WindowServer` termination:

```mermaid
sequenceDiagram
    participant Timer as "Curfew 1 Hz Timer"
    participant Coord as "OverlayCoordinator"
    participant AppKit as "AppKit / TextInput"
    participant WS as "WindowServer (ws_main_thread)"
    loop Every 1 s while overlay is visible
        Timer->>Coord: "tick() -> showLockout/Warning/Timer"
        Coord->>AppKit: "window.contentView = NSHostingView(...)"
        AppKit->>WS: "Allocate NSCampoLightweightUIHostWindow + CGXWindow"
    end
    Note over AppKit,WS: "Mac sleeps; leaked windows and 28 GB VM accumulate"
    WS-->>AppKit: "System wake / process exit tears down contexts"
    AppKit->>Timer: "NSAnimationManager drains autoreleased NSWindows (34 s hang)"
    Timer->>WS: "Curfew exits or closes windows"
    WS->>WS: "CGXWindow::release_window + CA::Render::Context::destroy (>40 s)"
    WS--xWS: "Watchdog kills WindowServer (40 s main-thread timeout)"
```

Three defects amplified the failure:

1. **Per-second `NSHostingView` replacement in `OverlayCoordinator`:** Every call to `showWarning(...)`, `showLockout(...)`, `showFloatingTimer(...)`, and `showDaybreak(...)` instantiated a fresh `NSHostingView` and assigned `window.contentView = ...`. Replacing `contentView` triggered `NSTextInputContext._performDwellingCheck` and `NSCampoLightweightUIController.setupHostWindow`, leaking host window wrappers on every tick.
2. **Unsafe window teardown on display disconnect:** Overlay window dictionaries were keyed by `NSScreen` object identity instead of stable `CGDirectDisplayID`, lacked `isReleasedWhenClosed = false` before calling `close()`, and did not explicitly detach `contentView = nil`.
3. **Unpaused `TimelineView` during sleep:** `SundownSky` ran a continuous SwiftUI `TimelineView(.animation(minimumInterval: 1 / 12))` and always evaluated sun/star geometry even when displays were off (`displayState: OFF`) and solar visibility was zero.

## Audit findings and fixes

### P0: Graphics, WindowServer, and display sleep

| Area | Issue before fix | Fix implemented | Verification |
| --- | --- | --- | --- |
| Overlay reconciliation (`OverlayCoordinator.swift`, `OverlayCoordinator+Reconciliation.swift`, `OverlayCoordinator+Daybreak.swift`) | `window.contentView = NSHostingView(...)` replaced on every 1 Hz tick; keyed by `NSScreen`; missing `isReleasedWhenClosed = false`; redundant `setFrame` calls. | Key windows by `UInt32` `CGDirectDisplayID`; allocate one `NSHostingView` per display bound to an `@Observable` content model updated in place; guard frame writes; prune stale displays via `tearDownWindow(_:)`. | `OverlayWindowLifecycleTests`, `DaybreakOverlayReconciliationTests` |
| Sky animation (`SundownSky.swift`, `DisplayActivityState.swift`) | `TimelineView` continued ticking while displays slept; vignette and invisible sun/star layers rendered inside animated timeline. | Observe display sleep/wake notifications via `DisplayActivityState` to pause `TimelineView`; move vignette outside timeline; skip sun/star draws below opacity threshold. | `OverlayWindowLifecycleTests.displayActivityStateTracksSleepAndWakeNotifications` |

### P1: 1 Hz main-thread I/O and process scans

| Area | Issue before fix | Fix implemented | Verification |
| --- | --- | --- | --- |
| Status publisher (`CurfewObservedStatusStore.swift`) | Read JSON, grabbed `flock`, and checked `lstat` on every tick within `refreshInterval`. | Short-circuit with an in-memory fast path using `lastPublishedSnapshot` before touching `FileManager` or locks when within `refreshInterval` and snapshot/owner match. | `CurfewObservedStatusTests.unchangedTicksWithinRefreshIntervalSkipDisk` |
| Durable lockout (`CurfewAppModel+DurableLockout.swift`, `LockoutDeadlineStore.swift`) | `reconcileDurableLockoutDeadline()` and `touchAppHeartbeat()` decoded JSON separately; heartbeat wrote every 1 s; JSON decoded twice per load. | Decode once via `RawLockoutDeadlineRecord`; return loaded record from `reconcileDurableLockoutDeadline()` to `touchAppHeartbeat()`; throttle legacy heartbeat writes to 30 s. | `TickPerformanceTests`, existing durable lockout tests |
| Enforcement health & ownership (`CurfewAppModel+Lifecycle.swift`, `CurfewAppModel+EnforcementOwnership.swift`) | `pollAndUpdateEnforcementHealth()` ran twice per tick; unlocked ticks polled lock ownership; `shutdownStatusLine` wrote unchanged values. | Pass `refreshHealth: false` from `displayTick()` when called inside `tick()`; check `ownershipNeedsUnlockedReleaseCheck` before acquiring locks while unlocked; equality-guard `shutdownStatusLine`. | Existing `CurfewAppModel` wiring tests |
| Protected work scans (`ShutdownWorkflow.swift`, `LiveProtectedWork.swift`) | `tick()` scanned `sysctl`/`utun` every second even outside shutdown countdown; `LiveProtectedWork` scanned processes even when process protection was off; `Bundle.main` checked per scan. | Add `ShutdownWorkflow.needsProtectedWorkContext(at:)`; cache `mainBundleAvailable` once; skip process/session enumerators when policy disables them. | `TickPerformanceTests.shutdownWorkflowSkipsProtectedWorkContextBeforeDeadline`, `LiveProtectedWorkTests.monitorSkipsDisabledSources` |
| Today activity & SQLite (`CurfewAppModel+DisplayClock.swift`, `CurfewAppModel+Lifecycle.swift`, `ActivityStore.swift`, `ReflectionStore.swift`, `WorkTimeAggregator.swift`) | `.time` mode queried SQLite `workedMinutesToday` at 1 Hz; `.hours` mode re-queried unchanged DB at 1 Hz; SQLite had 0 ms `busy_timeout`; aggregator sorted already-sorted arrays. | Skip `workedMinutesToday` when rule mode is `.time`; cache `(recorderID, startOfDay, mutationCount)` in `TodayActivityCache`; set `PRAGMA busy_timeout = 2000;`; add O(n) sorted check before sorting. | `TickPerformanceTests.workedMinutesTodaySkipsTimeModeAndCachesHoursMode`, `ActivityRollupsTests` |
| Audit autoclosure & tail read (`AuditLog.swift`, `AuditLogWriter.swift`) | `emitIfChanged` built detail dictionaries eagerly before checking `previous == newValue`; `lastLine(of:)` read up to 16 MB into RAM and split all lines. | Make `detail` `@autoclosure () -> [String: AuditValue]`; rewrite `lastLine(of:)` to seek backward from EOF in 4 KB chunks. | `AuditLogWriterTests.emitIfChangedSkipsDetailWhenUnchanged`, `AuditLogWriterTests.chainSurvivesLargeSegmentTailRead` |

### P2: SwiftUI 1 Hz invalidation, layout churn, and formatters

| Area | Issue before fix | Fix implemented | Verification |
| --- | --- | --- | --- |
| Calendar-day observation (`CurfewAppModel.swift`, `CurfewAppModel+Presentation.swift`, `CurfewAppModel+Reflection.swift`) | `currentDayToken` was `@ObservationIgnored`, forcing `JournalView` and `ThisWeekView` to read 1 Hz `currentTime`; `reflections(inWeekOf:)` lacked memoization; `menuBarHeaderLine` built full `snapshot`. | Make `currentDayToken` observable; add day-granular `currentDayDate` and optional `referenceDate` parameters on `thisWeekRollup` / `overridesByDeviceThisWeek`; memoize `reflections(inWeekOf:)`; return `statusLine` directly in `menuBarHeaderLine`. | `TickPerformanceTests.weeklyReflectionsMemoizeByWeekAndMutationCount`, `TickPerformanceTests.menuBarHeaderLineMatchesStatusLineWhenLocked` |
| Journal & Charts (`JournalView.swift`, `JournalReflectionsView.swift`, `ThisWeekView.swift`) | `ShareLink` rebuilt full Markdown every render; `JournalReflectionsView` recomputed trends/groups/week repeatedly inside `body`; `DayIntervention` generated random `UUID()` IDs per render. | Wrap `ShareLink` payload in lazy `WeeklyReflectionsShareDocument: Transferable`; hoist computed locals once per `body`; use deterministic `day + category` IDs on `DayIntervention`. | `Journal` and `ThisWeek` compile and snapshot tests |
| View polling timers (`SettingsView.swift`, `GettingStartedView.swift`) | Views created `Timer.publish(...).autoconnect()` publishers inline or without stopping once trusted. | Use structured SwiftUI `.task` / `.task(id: model.isAccessibilityTrusted)` sleep loops that cancel automatically on disappear or trust grant. | Compile & `CurfewTests` suite |
| Formatters & device ID (`MCPConsentSheet.swift`, `ScheduleModels.swift`, `Reflection.swift`, `DeviceRegistry.swift`) | Fresh `DateFormatter` / `ISO8601DateFormatter` instances allocated per call; `IOPlatformUUID` queried IOKit on every lookup. | Replace per-call formatters with thread-safe `Date.FormatStyle`, `ISO8601FormatStyle`, and `formatted(...)`; cache `IOPlatformUUID` in `cachedLocalDeviceID`. | `SchedulePolicyEngineTests`, `ReflectionExportTests`, `DeviceRegistryStoreTests` |

### P3: Resource leaks, sensors, and daemon/MCP disk writes

| Area | Issue before fix | Fix implemented | Verification |
| --- | --- | --- | --- |
| Key interceptor (`LockoutKeyInterceptor.swift`) | `uninstallTap()` disabled tap and detached source without invalidating the underlying Mach port. | Call `CFMachPortInvalidate(tap)` during `uninstallTap()`. | `LockoutKeyInterceptorTests` |
| `URLSession` & tasks (`AccountOAuthEnrollment.swift`, `NativeAccountDeviceEnrollment.swift`, `NativeAccountSyncTransport.swift`, `DeviceStatusReporter.swift`, `DocketBrowserPolicyClient.swift`, `HTTPRemoteCommandJWKSProvider.swift`) | Internally created ephemeral `URLSession` instances never called `invalidateAndCancel()`, leaking delegates and URLSession tasks; coordinator/transport deinit left tasks uncancelled. | Track `ownsSession` and call `session.invalidateAndCancel()` + cancel retained `Task` handles in `deinit` (converting `URLSessionDeviceStatusTransport` to a class). | `CurfewTests` sync & browser suites |
| Calendar & DeviceRegistry (`CalendarMonitor.swift`, `DeviceRegistry.swift`) | Polls unconditionally wrote `@Observable` properties, had zero `Timer.tolerance`, lacked `deinit` cleanup, and wrote CloudKit heartbeats even while idle. | Guard `@Observable` mutations on change, set `tolerance` (60 s / 10 s), clean up in `deinit`, and skip `store.writeHeartbeat` when `idleWatcher.isIdle`. | `DeviceRegistryStoreTests`, `DeviceRegistryMergeTests`, `CalendarPresentationTests` |
| Camera presence (`CameraPresenceSensor.swift`, `CameraPresenceEngine.swift`) | Engine lacked `deinit` teardown and captured frames at default ~30 fps even though analysis runs every 2 s. | Add `deinit` teardown on `queue` and cap hardware capture frame rate near 2 fps via `activeVideoMinFrameDuration` / `activeVideoMaxFrameDuration`. | Code inspection & `PresenceWiringHarness` tests |
| Browser controller & queues (`TaskBrowserEnforcementController.swift`, `DaemonCommandBackend.swift`, `DaemonRemoteCommandController.swift`, `RemoteCommandInboxStore.swift`, `MCPRequestQueue.swift`) | Browser controller read health twice and assigned `viewModel` unconditionally; daemon/MCP loops rewrote unchanged JSON files on every cycle. | Pass single `health` lookup and guard `viewModel != nextViewModel`; skip unchanged writes in `DaemonLocalCommandBackend`, `RemoteCommandResultExchangeStore`, and `MCPRequestQueue.pruneResolved`. | `TaskBrowserEnforcementControllerTests.unchangedRefreshSkipsObjectWillChange`, `DaemonCommandBackendTests.localBackendSkipsRedundantShadowWrite`, `MCPRequestQueueTests.pruneSkipsRewriteWhenUnchanged` |

## Best practices for Curfew (Swift & macOS)

1. **Update AppKit/SwiftUI window content in place:** Never assign a new `NSHostingView` onto an existing `NSWindow` inside a repeating timer. Mutate an `@Observable` state object bound to the single root view once at window creation, set `isReleasedWhenClosed = false` on programmatically closed windows, and explicitly clear `contentView = nil` when tearing down.
2. **Pause animations during display sleep:** Gate `TimelineView`, Core Animation, and polling loops on `NSWorkspace.screensDidSleepNotification` and `NSWorkspace.willSleepNotification` so sleeping displays burn zero CPU or WindowServer commits.
3. **Keep 1 Hz loops O(1) and memory-only:** Reserve `sysctl`, IOKit, `FileManager` directory scans, Security framework calls, SQLite queries, and JSON disk writes for actual state transitions or explicit coarse intervals. Short-circuit with equality checks and `@autoclosure` arguments before building payloads or taking `flock`.
4. **Separate high-frequency and coarse-frequency `@Observable` state:** Never let calendar-day, week-summary, or settings views depend directly on a 1 Hz `currentTime` property. Expose day-granular tokens or precomputed status lines, and memoize rollups on `(recorderIdentity, windowStart, mutationCount)`.
5. **Own and invalidate every system resource:** Pair every self-allocated `URLSession` with `invalidateAndCancel()` in `deinit`, call `CFMachPortInvalidate` on event taps, stop `Timer`/`Task`/`AVCaptureSession` instances in `deinit`, and set explicit `Timer.tolerance` on non-urgent background timers for App Nap coalescing.

## Verification status and remaining gaps

The following automated checks passed after the final Swift edit:

- **Formatting (`./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests --lint`):** Passed with `0/499` files requiring formatting (6 skipped).
- **Linter (`swiftlint lint --strict`):** Passed with `0` violations and `0` serious issues across `358` files.
- **`CurfewKit` package suite (`swift test --package-path CurfewKit`):** Passed all `140` executed tests (`5` XCTests in `CurfewProtocolBridgeTests`, `7` XCTests + `96` Swift Testing cases in `CurfewKitTests`, `4` Swift Testing cases in `CurfewCtlTests`, `0` in `CurfewMCPTests`, and `28` Swift Testing cases in `BrowserNativeHostTests`).
- **`CurfewTests` unit suite (`xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests`):** Passed all `96` XCTest cases and `1,012` Swift Testing cases across `172` suites.
- **Debug build (`xcodebuild build -project Curfew.xcodeproj -scheme Curfew -configuration Debug -destination 'platform=macOS'`):** Succeeded.

Two verification items remain outside this session:

- `CurfewUITests` did not run because full UI automation was out of the unit/build verification scope here.
- An overnight real-hardware sleep/wake soak run on the installed app remains to confirm field stability over multiple days.
