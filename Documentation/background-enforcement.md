# Background enforcement

Maintainers should use this document to verify that window visibility never controls enforcement and to test process recovery before a release.

Curfew keeps its existing schedule engine in the app process. A user-session supervisor restores that process after termination. This avoids moving extensions, overrides, account releases, and overlays into a second enforcement implementation.

## Component diagram

The diagram shows the three process components involved in recovery.

```mermaid
flowchart LR
    launchd[User-session launchd] -->|Starts and restarts| supervisor[curfew-supervisor]
    supervisor -->|Checks process; launches with --background| app[Curfew]
```

The supervisor checks the Curfew process every five seconds and reacts to workspace termination notifications. It launches the app without activating it or restoring ordinary windows. Curfew creates lockout overlays when its schedule requires them. Closing every ordinary window leaves the timer running.

The root daemon remains optional. The supervisor runs as the signed-in user and adds no privileged capability. Users can still disable background services through macOS. This version addresses Quit, Force Quit, crashes, and login recovery; it does not claim resistance to service removal.

While the user-session lockout deadline record is unexpired, the supervisor relaunches Curfew as soon as the previous launch completes instead of backing off, so repeated kills cannot buy uncovered minutes. Ordinary crash recovery keeps its 5–60 second back-off.

While a lockout is enforced, Curfew vetoes an ordinary quit and hides Quit Curfew. Logout, restart, and shutdown still terminate it: the delegate allows a quit after `NSWorkspace.willPowerOffNotification` or when the quit Apple event carries a logout, restart, or shutdown reason. A pending update install therefore waits until curfew lifts.

Only a recognized Curfew identity can hold the shared enforcement-owner record. A live process with an unrecognized bundle identifier no longer makes the app stand by, matching the daemon's existing check.

## Registration and recovery

Completed onboarding enables background registration. Existing users register on their first upgraded launch. An approval requirement or registration failure remains visible in enforcement settings. Curfew removes the legacy lockout-only agent only after macOS reports the supervisor enabled.

Production and development use separate service identities. Ordinary Debug builds, demo captures, and unit hosts never register a service. Explicit signed staging validation requires the bundle Boolean `CurfewAcceptanceFixture`, the current development identity, and isolated fixture state. `CURFEW_STAGING` alone selects staging endpoints and cannot enable supervisor registration. Development registers `studio.hypertext.apps.curfew.dev.supervisor`; production registers `studio.hypertext.apps.curfew.supervisor`. The helper lives in `CurfewKit/Sources/curfew-supervisor/`.

The supervisor resolves its executable through dyld because launchd can supply relative service arguments. The helper bundle phase runs SwiftPM on every Xcode build. SwiftPM tracks source dependencies and rebuilds changed helpers before Xcode copies and signs them.

Runtime grant state is stored separately from telemetry. Curfew saves it atomically before applying a grant and restores it before its first evaluation. Restarting cannot refill weekly budgets or remove an unexpired local override. Because the runtime file is user-writable, a restored `overrideUntil` stands only when the recorded override log has a grant at or before it, and is clamped to that grant's time plus the configured override duration. Existing signed remote releases and durable deadlines retain their existing authority.

The first upgrade reconstructs extension and override usage from existing local history. Older versions did not record snooze grants, so Curfew cannot recover that historical daily value. Grants issued by this version survive subsequent restarts.

In-app uninstall is refused while the schedule is locked or a durable deadline is still running, with the message "Uninstall is available once curfew lifts." App, shell, and Homebrew uninstall paths unregister recovery before removing state. A failed unregister aborts removal. Successful app uninstall stops the timer, wake observers, keyboard shield, and enforcement ownership before deletion. Homebrew also unregisters during upgrade/reinstall; successful explicit unregister clears the registration-attempt marker so the replacement build can register on launch.

### Clock recovery

A backward clock correction preserves the remaining missing-supervisor startup grace. The app also resumes its authenticated heartbeat immediately after an observed backward correction, then returns to its existing thirty-second cadence, so a corrected daemon never mistakes a live app for a missing one.

The daemon keeps raw receipt timestamps intact and tracks elapsed age separately in `DaemonHeartbeatClock`. An observed backward correction rebases only that age reference. A future stamp loaded after a restart receives the normal grace instead of an immediate action or a timeout stretched by the whole skew. Successful authenticated arm and heartbeat receipts reset the age only after storage commits, even if the timestamp repeats; rejected or uncommitted requests do not. The legacy atomic-file path also checks file identity, so a replacement at the same timestamp counts as fresh. An untrusted legacy file still cannot refresh authenticated authority.

Clock observations are tracked even while delivery or file reads are throttled. A correction inside those intervals cannot refill warning grace or strand a live app heartbeat, and repeated observations at the same instant keep the throttle.

## App replacement

Sparkle, Homebrew and a manual copy all replace `Curfew.app` while the daemon and the supervisor are running. Each helper keeps executing the old file. After upgrading from 0.0.17 to 0.0.21, the app could not connect to the old daemon, and `curfew-ctl status` reported `enforcement_degraded` until an administrator restarted it. No step below asks for an administrator password.

### Helper handoff

Each helper records the device, inode, size and modification time of its own executable at launch. The daemon checks them on every 15-second pass, and the supervisor checks them every five seconds. A helper exits with status 0 only after all of these hold:

- No lockout is active.
- A different file is at the launch path, and it was the same on the previous check. A copy in progress therefore does not count.
- The new app bundle passes strict signature validation for this app identifier and signing team, and the new helper executable passes it for its own identifier.

A missing, partly copied, unsigned, tampered or foreign bundle leaves the running process in place with its enforcement state. A refused bundle is checked again on the fourth following observation.

A lockout defers the handoff because launchd starts the replacement only after the helper exits. In a drag-installed app, the signed-in user can delete the bundle in that interval, which would leave no process to enforce. The running helper keeps enforcing from memory even when its files are gone.

```mermaid
sequenceDiagram
    participant installer as Installer
    participant helper as Running helper
    participant launchd
    participant replacement as New helper
    installer->>helper: Replaces Curfew.app
    helper->>helper: Sees the same new file twice
    helper->>helper: Verifies the new bundle
    helper->>launchd: Exits with status 0
    launchd->>replacement: Starts it from the new bundle
    replacement->>replacement: Loads persisted enforcement state
```

The daemon also stays when a shutdown it issued is pending, because only that process remembers it must be able to cancel it. It checks between remote command discovery passes on its state queue, so no mutation is half applied at exit.

### What restarts the daemon

`StartInterval` restarts the daemon within 15 seconds of a clean exit, and a connection to its Mach service starts it sooner. A user-domain probe with the same two scheduling keys confirmed the 15-second restart on macOS 27.2 on November 29, 2026.

The plists through 0.0.23 also had a `KeepAlive.PathState` condition on a `lockout-active` file that nothing wrote, so it never fired. It was removed and the restart behavior did not change.

The root-owned deadline, the authenticated heartbeat stamp and the deferral marker survive the restart. The new daemon measures heartbeat age from the stored stamp and grants no fresh grace. The supervisor is restarted by `KeepAlive`.

### Replacement during a lockout

The old helpers keep running until the lockout ends, then hand off. The cost is that a relaunched new app cannot connect to the old daemon, its heartbeats do not arrive, and the daemon can shut the Mac down. Curfew accepts a shutdown over an unenforced window. Sparkle does not cause this because a lockout vetoes the quit that its install needs. A Homebrew upgrade is refused: its early uninstall script runs `--unregister-background-service`, which fails while a lockout deadline is running. That refusal ships with the installed app, so upgrades from 0.0.22 and earlier do not have it.

### A replaced app that keeps running

A manual copy over a running app leaves the old version in memory. The app quits when the bundle on disk has another version and the supervisor has checked in from that version for 60 seconds. The supervisor then opens the new app in the background. The supervisor verified the new bundle before it restarted from it, so an incomplete or foreign bundle never causes a quit.

The app stays while a lockout, a warning, Sunrise or an open Curfew window would be interrupted, and whenever the supervisor is not enabled, current and healthy.

### App-side repair

Helpers shipped through 0.0.22 never exit on their own, and launchd can leave a replaced supervisor failing with `EX_CONFIG` (78). The Release app repairs both from its enforcement tick, at most once per app version:

| Helper                                      | Fault, seen without interruption | Action                                                        |
| ------------------------------------------- | -------------------------------- | ------------------------------------------------------------- |
| Supervisor without a fresh health record    | 90 seconds                       | Unregister and register the agent                             |
| Supervisor checking in from another version | 90 seconds                       | Unregister and register the agent                             |
| Daemon enabled but unreachable              | 120 seconds                      | Confirm it is still unreachable, then unregister and register |

Nothing is removed during a warning or a lockout, and the app asks again immediately before each removal. A gap of more than 15 seconds between observations restarts the clock, so a Mac waking from sleep does not mistake a healthy helper for a silent one. A running app whose own bundle has changed on disk repairs nothing.

Curfew records an owed registration before it removes one, so a quit or a failure partway is finished on a later launch. A daemon that could not be registered again stays reported as a failed registration instead of an absent helper. macOS may ask for approval again in System Settings. Whether it does for an already approved daemon is unverified on a signed build, and approval there needs an administrator.

## Release evidence

The acceptance run must show no ordinary window before lockout, an overlay after the scheduled transition, recovery after both Quit and Force Quit, and cleanup with no later restart. A signed staging run must verify the embedded helper signature and real SMAppService status. Login recovery requires a real logout/login acceptance run; a mocked process list does not prove it.

The background fixture retains the current demo-session isolation while allowing its real timer to advance. The root daemon must not issue shutdown during staging acceptance. Use the Debug fixture with its isolated stores and disabled destructive effects. Record evidence and any remaining gates in the release runbook.

Only the background acceptance scenario in Debug compiled with `CURFEW_STAGING` honors the bundle's `CurfewAcceptanceKeyboardShield` Boolean. This explicit opt-in lets the isolated fixture install the real keyboard shield after Accessibility approval. Ordinary captures and test hosts cannot intercept keys. The fixture still blocks shutdown, browser-host installation, and shared enforcement ownership. Its local report includes Accessibility trust, OS-enabled keyboard-shield state, and the same enforcement-health verdict shown to users. These fields are local acceptance evidence and do not change a remote protocol.

Rollback unregisters the new supervisor before installing an older version. Preserve schedules and runtime state. Do not delete user data to undo service registration.

Ordinary visual captures retain their seeded health across activation. The real background acceptance session still receives activation and wake recovery. Native fixture regressions verify that distinction so a marketing failure state cannot replace live acceptance behavior.
