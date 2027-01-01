# Architecture

> **Three-repo layout:** this doc describes the **`curfew`** repo (the macOS app + the local `curfew-mcp` binary + the license-issuer Worker). Curfew Sync's coordinator (Hono + Durable Objects + D1 + Better Auth) lives in [`curfew-sync`](https://github.com/TheHypertextStudio/curfew-sync); the shared wire-format contract (MCP tool schemas, pending-request shapes) lives in [`curfew-protocols`](https://github.com/TheHypertextStudio/curfew-protocols) and is consumed here via SPM. See `AGENTS.md` §"Repo topology" and §"Cross-repo changes" for the full layout and change-coordination protocol.

## Background enforcement

Curfew owns schedule evaluation, notifications, keyboard interception, and overlay windows throughout the process lifetime. Its main and Settings windows only present state. A bundled user-session `curfew-supervisor` agent runs under launchd through `SMAppService.agent`. It watches termination and reconciles every 5 seconds, then asks Launch Services to reopen the same bundle with `--background` without activation. The app suppresses ordinary windows and restoration on that launch. Its timer uses common run-loop modes and an activity assertion that permits system sleep. Wake performs a fresh evaluation before reasserting lockout.

The supervisor never computes a schedule. The optional root daemon retains its existing role. Local runtime grants and spent budgets are atomically stored before a grant takes effect, then restored before initial evaluation. Durable lockout and remote-release verification remain separate constraints. Service approval/error status appears in Protection settings. Uninstall stops recovery before removing state.

The component diagram and failure/rollback decisions are in [background-enforcement.md](background-enforcement.md). Signed acceptance is required by [RELEASE.md](RELEASE.md).

## Accessibility and Dynamic Type

Standard UI views scale with system text size through `View.sundownFont(_:size:)` or `@ScaledMetric` (keeping fixed proportional sizes only where text is sized to a canvas, widget, or printed card). Color-coded status tones (`SettingsDetailTone`) and Journal offset bars (`JournalOffsetBar`) read `@Environment(\.accessibilityDifferentiateWithoutColor)` to add explicit text prefixes or directional glyphs alongside color. View-scoped data loads use `.task` so SwiftUI cancels work automatically on teardown.

## Swift concurrency standard

`CurfewKit` (`swift-tools-version: 6.0`) and `CurfewWidget` (`SWIFT_VERSION = 6.0`) compile in Swift 6 language mode. Every target in `Curfew.xcodeproj` sets `SWIFT_STRICT_CONCURRENCY = complete`, so data-race diagnostics are visible on every build while the main `Curfew` app target, screen saver, and test targets remain on `SWIFT_VERSION = 5.0` until the remaining `CurfewProtocols` and AppKit diagnostics are cleared.

## Module map

```
Curfew.app
├── CurfewKit/Sources/CurfewKit/    Pure domain, storage, settings, and MCP queue types
│   ├── Domain/
│   │   ├── CurfewEnforcementEngine   Stateless (schedule, now, budget) → CurfewEvaluation
│   │   ├── ScheduleModels            CurfewSchedule, DayRule, Weekday, SchedulePreset
│   │   ├── SchedulePolicyEngine      Classifies schedule edits as stricter/weaker/no-op
│   │   ├── WarningStage              T-30 / T-15 / T-5 / T-2 / T-1 / lockout enum
│   │   ├── ExtensionBudgetTracker    Weekly budget with reset-weekday logic
│   │   ├── OverrideRequestPolicy     "Convince me" cooldown and justification gate
│   │   ├── PresenceState             HID + camera fusion → working / present-idle / absent / unknown
│   │   ├── DistractionWarningPolicy  When a present-but-idle user gets a nudge (see presence-detection.md)
│   │   ├── BrowserWorkPolicy       Task-scoped destinations, mappings, grants, breaks, and cooldowns
│   │   ├── BrowserWorkPolicyReducer  Deterministic session transitions and fail-closed snapshots
│   │   └── Reflection                Reflection gate value types (gate, prompt, answer, mood)
│   ├── Storage/
│   │   ├── ActivityEvent / ActivityStore  sqlite3 C API — lifecycle/extension/override events
│   │   ├── ActivityRollups          Daily/weekly aggregation for This Week view
│   │   ├── ReflectionStore          sqlite3 C API — morning/evening reflection content
│   │   ├── LockoutDeadlineStore     Durable lockout deadline survives reboot
│   │   ├── AuditEvent / AuditLog    Append-only JSONL audit trail (see audit-log.md)
│   │   ├── AuditLineEncoder         Canonical serialization + SHA-256 hash chain
│   │   ├── AuditLogWriter           O_APPEND writer, rotation, chain recovery
│   │   └── AuditTokens              Stable wire tokens + schedule digest
│   ├── Settings/
│   │   ├── PresenceDetectionPolicy  Camera consent + nudge cadence; camera off by default
│   │   ├── CurfewSettingsStore      UserDefaults persistence for CurfewSettings + reflection config
│   │   ├── ReflectionConfiguration  User-editable per-gate prompts + enable flags
│   │   ├── EnforcementSnapshot      Shared snapshot type for app + widget
│   │   └── SharedPaths              File-path constants used across surfaces (see curfew-flow.md)
│   └── MCP/
│       ├── MCPPendingRequest        Queue payload + provenance metadata
│       ├── MCPRequestQueue          Append-only JSON-lines queue file
│       └── MCPRequestSigner         HMAC-SHA256 per-install signing
│
├── Curfew/Core/Features/  App-only features that depend on Apple frameworks
│   ├── IdleWatcher               CGEventSource idle detection, 5-min default cutoff
│   ├── CameraPresenceSensor      AVFoundation + Vision person detection (opt-in, off by default)
│   ├── PresenceMonitor           Fuses idle + camera; sole owner of the camera consent gate
│   ├── LicenseGate               Ed25519 offline license key verification (CryptoKit)
│   ├── LicenseKey                Codable payload: email, product, orderID, issuedAt
│   ├── CalendarMonitor           EventKit — today's events, Pro + flag gated
│   ├── CloudKitSyncEngine        CKRecord last-write-wins sync (Pro, flag gated)
│   ├── CheckpointSyncRecord      Reflections to and from encrypted checkpoint entries (see curfew-sync.md)
│   ├── DocketBrowserPolicyClient Separate OAuth, MCP polling, and destination-review client
│   └── WorkTimeAggregator        Per-day work-minute aggregation from ActivityStore
│
├── Curfew/App/           @MainActor orchestration
│   ├── CurfewAppModel            Central @Observable model: tick loop, state, actions
│   ├── CurfewAppModel+Actions    User-initiated mutations (override, extension, schedule)
│   ├── CurfewAppModel+Lifecycle  Reactions to state changes, day rollover, shutdown
│   ├── CurfewAppModel+Presentation  Menu bar symbol, status line, snapshot shape
│   ├── FeatureFlags              Runtime on/off for deferred modules
│   ├── OverlayCoordinator        NSWindow management across all displays/Spaces
│   ├── LockoutKeyInterceptor     CGEventTap for ⌘⇥, ⌘Q, ⌘⌥Esc during lockout
│   ├── WarningNotificationManager  UNUserNotificationCenter bridge
│   ├── MCPRequestMonitor         Polls queue file for pending AI write requests
│   ├── PersistentLockdown        Respawning LaunchAgent for bypass deterrence
│   └── PrivilegedHelperManager   SMAppService registration for the root daemon
│
├── Curfew/UI/            SwiftUI views
│   ├── ContentView               Main workspace window shell
│   ├── MenuStatusCard            Status card hosted at the top of the native menu bar menu
│   ├── SettingsView              tabbed: true → Settings window; false → sidebar pane
│   ├── Settings/                 Standalone Settings panel views and copy helpers
│   ├── LockoutOverlayView        Full-screen dim + extend + override UI
│   ├── Destinations/Journal*     Journal: stop times, the one thing, extra time, readiness
│   ├── LicenseView               Activate / deactivate Pro license key
│   ├── PurchasePromptView / ProGate  Gate wrapper for Pro-only surfaces
│   ├── MCPConsentSheet           Approve / deny queued AI write requests
│   ├── DayRuleRow                Per-day schedule editor row (Apply to all shortcut)
│   └── HoldToConfirmButton       Deliberate hold interaction, reusable
│
└── CurfewWidget/         WidgetKit extension (enabled in shippingV1, Pro gated)
    ├── CurfewWidget              StaticConfiguration, small and medium families
    ├── CurfewWidgetProvider      TimelineProvider — reads mirrored settings + live state
    ├── CurfewWidgetTimeline      Forecast, one entry per changing minute (see widget.md)
    ├── CurfewWidgetEntry         TimelineEntry snapshot
    ├── CurfewWidgetFace          Presentation and small/medium faces
    └── CurfewWidgetView          WidgetKit wrapper around the face

CurfewKit/                local Swift package (in its own subfolder, not the repo root,
│                         so opening the repo folder lands on Curfew.xcodeproj).
└── Sources/
    ├── CurfewKit/        SPM library — Domain, Storage, Settings, and MCP queue types
    │                     live here canonically. `Curfew.xcodeproj` references this
    │                     package locally and links the `CurfewKit` library product
    │                     into the app, widget, and CLI tools; every consumer
    │                     `import CurfewKit` (one compiled copy, no dual-compilation).
    ├── curfew-supervisor/ Background recovery agent; never evaluates schedules.
    ├── curfew-ctl/       ArgumentParser CLI — status, schedule, budget, activity, override.
    │                     Reads and edits shared storage directly (`loadChecked()` and
    │                     `ScheduleEdit`); `override` fails with lockout-screen guidance.
    │                     See `Documentation/cli.md`.
    ├── curfew-mcp/       MCP server — stdio transport, JSON-RPC 2.0.
    └── curfew-daemon/    Root-enforced shutdown when the app dies mid-lockout.

CurfewTests/              Unit tests, no UI dependencies (in the Xcode project)
```

## Key design decisions

### v0.1 shipping contract

`FeatureFlags.shippingV1` is the only Release preset. It enables WidgetKit,
the local MCP server, and the privileged helper. CloudKit and Calendar remain
compiled but their engines never start and their UI is hidden. Release signing
therefore carries only Apple Events and App Group capabilities; iCloud and APS
entitlements are intentionally absent. The deployment floor is macOS 26.

### Pure enforcement engine

`CurfewEnforcementEngine` is a stateless function: `(schedule, now, extensionMinutes, overrideUntil, warningIntervals) → CurfewEvaluation`. It has no side effects and no stored state. The app model calls it every second and reacts to the result. This makes every enforcement behavior trivially testable and keeps the Core completely independent of AppKit.

### `CurfewKit` as the shared library

Everything shares a single SPM library, `CurfewKit`, whose source lives canonically under `CurfewKit/Sources/CurfewKit/` and is auto-discovered by SPM. The package sits in its own `CurfewKit/` subfolder (not the repo root) so opening the repo folder in Xcode resolves to `Curfew.xcodeproj`, not a package-only window. `Curfew.xcodeproj` references the package locally and links the `CurfewKit` library product into the app, the widget, and the bundled executables — every consumer `import CurfewKit`. There is one compiled copy of CurfewKit (no dual-compilation); a new file dropped into `CurfewKit/Sources/CurfewKit/{Domain,Storage,Settings,MCP}/` is picked up by SPM automatically and is visible to every consumer once it is marked `public`. (An earlier revision compiled these files directly into the app/widget targets via `PBXFileSystemSynchronizedRootGroup`, with no `import` on the app side; that dual-compile was replaced by the conventional library-product dependency.)

### Feature flags + license as two separate gates

`FeatureFlags` controls whether a code path is _reachable at all_ (off by default for incomplete features). `LicenseGate` controls whether a reachable feature is _unlocked_ for the user. Both must pass for Pro surfaces to activate. This means a free-tier user who reverse-engineers the binary still hits the license check; a Pro user on an early build still hits the feature flag.

### Long-term gate seams

The activity log schema carries optional `gateKind` and `reflection` fields. MCP tool verbs use generic names where sensible so future gate types (morning intent, midday check-in, evening retrospective) can land as sibling tools rather than overloads of the existing ones. `CurfewEnforcementEngine` is intentionally narrow — future gate types will live as sibling engines, not as modifications to the existing one.

### CloudKit sync strategy

The dormant v0.2 implementation splits the private database into four record types — `Settings`, `Device`, `DeviceActivity`, `LockoutState` — collected in `Core/Features/CloudKitSchema.swift`. `Settings` preserves the earlier single-record JSON payload for back-compat. `Device` and `DeviceActivity` carry per-Mac identifiers + 60 s heartbeats; `DeviceRegistry` publishes them and drives the Settings → Devices list. `LockoutState` carries the live warning/lockout snapshot so a Mac joining the warning phase mid-escalation can align with whichever device entered warning first.

Delivery is push-based: `CloudKitSyncEngine.start()` registers a deterministic `CKDatabaseSubscription`, and silent APS notifications trigger a pull on remote change. Conflict resolution stays last-write-wins on `modifiedAt` — small values, rare edits, minor consequences.

### Privileged enforcement channel

The app and `curfew-daemon` communicate through the
`studio.hypertext.curfew.daemon` Mach service using
`CurfewDaemonXPCProtocol`. The daemon validates the connecting process against
the exact Team ID `T95VDD3A4W` and app bundle ID
`studio.hypertext.apps.curfew` before accepting a request. Development flavors
pin their own app IDs. The service name and storage domains remain stable; see
[app identity migration](app-identity.md). It exclusively owns
`/Library/Application Support/Curfew/lockout-state.json`; the directory is
root-owned mode `0755` and the atomically replaced state file is mode `0600`.

An arm request persists a UUID-bearing deadline. The app heartbeats that ID;
if the heartbeat is stale for more than 90 seconds while the deadline remains
active, the daemon records the one-shot shutdown decision before invoking
`/sbin/shutdown -h +1`. Relaunch reconciliation treats an active daemon
deadline as authoritative over missing or weaker user-side state. Completion
is limited to natural expiry or an approved override, and uninstall preparation
is rejected during an active lockout. Client RPCs have a five-second deadline;
unavailable, unauthorized, stale, and registration failures degrade the shared
enforcement-health status.

### MCP transports

Two transports share the same `MCPServer.handle(line:)` dispatcher:

- **stdio** — the default. Claude Desktop spawns `curfew-mcp` and pipes stdin/stdout.
- **Streamable HTTP** — opt-in via Settings → Advanced → Expose MCP over localhost HTTP. Binds `127.0.0.1:9847` with accept-time filtering so non-loopback remotes are rejected. Useful for editors-over-SSH and multi-process setups.

Writes use a Unix-socket seam (`~/Library/Application Support/Curfew/mcp.sock`) that falls through to the JSON request queue when the socket is unavailable. v0.2 ships the client API + the app-side server seam; the POSIX listener itself lands in a later revision.

### Task-scoped browser policy

Curfew owns browser policy. Docket reports active work through the public
`docket://hub/active-work` resource, and Athena reviews unknown destinations
through `review_work_destination`. These contracts do not use Curfew Sync or
`curfew-protocols`.

`BrowserWorkSessionReducer` accepts timestamped Docket observations and emits a
deterministic local policy snapshot. A timer stop changes tracking to idle but
does not end the session. Any active-work response with a null task triggers an
exact read of the retained task, even when tracking says running or paused. Only
an explicit terminal state or archive timestamp from the exact-task read ends
retained work. Any terminal task in active work ends the retained session, even
when its identifier differs. A task change creates a new session identifier and
drops every grant and cooldown. The reducer keeps known scopes during a service
failure and blocks every unknown destination. The extension-facing snapshot
contains only the current task ID and title. It serializes temporary grants with
their expirations separately from base scopes. Consumers evaluate grant and
break expiration against their current clock after restoring a cache.
Curfew validates every scope before the reducer can store it. Curfew also rejects
a destination-review result when its captured session ID no longer matches the
current session.

`DocketBrowserPolicyClient` registers an OAuth public client at Docket, requests
only `work:read`, `agents:run`, and `offline_access`, and stores its client ID and
tokens in a Docket-specific Keychain service. It polls every 30 seconds without
a session and every five seconds with one. The transport parses Docket's
Streamable HTTP SSE envelope. It requires JSON-RPC 2.0, matches each response to
the request ID captured before the network wait, and requires the negotiated MCP
protocol version. Concurrent first calls share one initialization. Exact-task
reads do not change the ordering watermark for active-work observations. The
client permits one token-refresh retry after a 401 and one reinitialization retry
after a dead MCP session. Both retry paths stop after the second failure.
`BrowserNativeRuntime` publishes the snapshot through the signed browser store.
`TaskBrowserEnforcementController` keeps the one Settings panel, persisted setup
facts, local mappings, reducer actions, and native publications on the same
runtime graph. It treats live health as a status signal rather than proof that
initial setup never happened. This distinction prevents a transient outage from
silently disabling a retained fail-closed session.
The bundled native host exposes only `browser-host/1`. The
`@curfew/chrome-extension` worker caches the snapshot and installs a missing
base block before its first complete ruleset. Later policy or current-clock
expiry changes replace the persisted ruleset with one validated atomic update. See
`Documentation/browser-enforcement.md`, `Documentation/chrome-extension.md`,
and the linked sequence diagram for the boundary and privacy rules.

## Deployment endpoint ownership

`deployment/environments.json` is the canonical environment manifest. Generated Swift profiles, appcast xcconfig, associated domains and site metadata share it with commit/hash-bound backend artifacts. Operational origins are configuration; tool scopes, schema IDs, bundle IDs and Keychain service identities remain stable. `AccountDomainAuthorizationMigration` removes obsolete production authorization without deleting device identities, encryption keys or local content. See `domain-migration.md` for cf adoption, service retirement, provider acceptance and rollback.
