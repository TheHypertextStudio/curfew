# How the Curfew command-line tool works

Curfew is a macOS application that enforces daily work-hour boundaries. It dims screens with escalating warnings before your cutoff time, locks your Mac into a full-screen rest screen at curfew, optionally steps you through a Sunrise morning routine at unlock, and can shut down or keep the machine locked until morning through a background daemon.

`curfew-ctl` is Curfew's beta command-line interface. Read this document if you want to understand why Curfew has a terminal tool, how it shares state with the Mac app without breaking enforcement rules, and where safety boundaries stay intentionally strict. If you want command flags and syntax, run `curfew-ctl --help` or `curfew-ctl explain <code>`. If you need the cross-product rules for flags, JSON formatting, color, paging, and exit codes, read the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md).

## Why Curfew has a command-line tool

Curfew exposes three separate interfaces, and each one serves a different moment in your day.

`Curfew.app` is the primary desktop interface. It renders the menu bar countdown, settings panels, full-screen lockout displays, morning Sunrise prompts, and interactive hold-to-confirm controls. It is built for visual awareness and deliberate friction when you are tempted to push past bedtime.

`curfew-ctl` is a terminal and automation interface for people who work in shells or administer Macs over SSH. It lets you check status, inspect activity and reflection history, queue an extension, edit future schedules without opening settings windows, wrap long-running builds in a temporary protection lease, and handle emergencies when enforcement stalls or a pending shutdown needs to be stopped over SSH.

`curfew-mcp` is a local Model Context Protocol server for AI coding assistants. It stays separate from `curfew-ctl` because software written or triggered by an assistant requires explicit in-app consent sheets and its own request queue rather than direct terminal control.

The central design problem for `curfew-ctl` is balancing scriptability with self-enforcement. A command-line tool needs predictable flags, dry runs, machine-readable `--json` output, and clean exit codes. At the same time, a shell script or terminal shortcut must never let you undo a curfew you already crossed.

## How curfew-ctl fits into the Curfew system

`curfew-ctl` does not run as a background service and does not talk to a remote server. It is a local process that reads and edits the same files on disk that `Curfew.app` and the root helper `curfew-daemon` use.

### One shared source of truth

Both `curfew-ctl` and `Curfew.app` store state in Curfew's standard macOS container under `~/Library/Application Support/Curfew/` and the `studio.hypertext.curfew` preferences suite (or their Studio Dev equivalents when `CURFEW_FLAVOR` selects a development build).

`curfew-ctl` refuses independent CLI-only config paths such as XDG overrides for app data. Allowing the terminal tool to read or write a separate folder would split the CLI's view of your schedule from the schedule `Curfew.app` and `curfew-daemon` actually enforce.

For the same reason, settings commands load the durable schedule through checked reads (`loadChecked()`). If saved schedule data is corrupt or unreadable, `curfew-ctl` stops with data-error exit code `65` and leaves the damaged file untouched instead of quietly falling back to permissive defaults.

### How CLI changes reach the running app

When you edit settings in a terminal, `curfew-ctl` coordinates with the running `Curfew.app` process through shared storage rather than keeping you waiting for UI events or requiring an app restart.

```mermaid
sequenceDiagram
    participant CLI as External writer (curfew-ctl)
    participant Store as Shared storage & UserDefaults
    participant App as CurfewAppModel (1 Hz tick)

    CLI->>Store: Commit local-schedule.json (fails with 75 on conflict)
    App->>Store: Check schedule timestamp each tick
    App->>Store: Reload schedule and log CLI audit entry

    CLI->>Store: Write preferences and touch external-preferences.stamp
    App->>Store: Check stamp token each tick
    App->>Store: Reload non-schedule preferences live
```

Schedule edits and preference edits use two separate mechanisms because their concurrency rules differ:

- **Schedule edits commit directly to `local-schedule.json`:** `curfew-ctl schedule set` computes the change using the same `ScheduleEdit` rules the Mac app uses and writes the schedule file with optimistic concurrency checks. If you edit the schedule in `Curfew.app` at the same instant, the CLI fails cleanly with `state.changed` (exit `75`) instead of clobbering your in-app change. On the next 1 Hz tick, `CurfewAppModel` notices the file's new modification timestamp, adopts the schedule, and records any pending change in the audit log under the `.cli` actor.
- **Preference edits signal via `external-preferences.stamp`:** Non-schedule settings—such as Sunrise, rest appearance, automatic schedule consent, and weekly allowances—live in shared `UserDefaults` and checked settings storage. When external tools update those values and touch `external-preferences.stamp` through `ExternalPreferencesCoordinator`, `CurfewAppModel` detects the new stamp token on its next tick and reloads them live while keeping lockout guards intact.

### Live enforcement state versus saved data

Read commands behave differently depending on whether they query stored history or live enforcement phase.

Saved data—schedules, weekly budget counters, activity history, reflections, protected-work claims, and audit logs—stays accurate on disk whether `Curfew.app` is open or closed. Commands that read those stores inspect disk directly and fail with an error if a file is unreadable rather than inventing empty results.

Live enforcement state—such as whether the screen is currently dimmed in a warning stage or locked down—comes from `CurfewAppModel`. When the Mac app is closed or its heartbeat file is stale, `curfew-ctl status` reports that live state is unknown rather than recomputing an approximate answer that could drift from what the enforcement engine actually did.

## Anti-bypass rules and safety boundaries

Curfew treats the terminal as a peer to the Mac UI: commands should feel native and direct, yet they obey every boundary rule that prevents impulsive mid-lockout bypasses.

### Cooldowns and lockout freezes

Tightening a rule takes effect immediately because reducing late-night work time aligns with your commitment. Making the schedule stricter or lowering a weekly extension limit applies on the spot.

Loosening a rule waits. Extending your curfew later, adding a day off, or raising a weekly limit enters a pending cooldown tracked by the shared policy engine. If you run two CLI schedule edits in a row while a cooldown is open, the second builds on the pending schedule without resetting or shortening that cooldown.

While your Mac is actively locked down, `CurfewAppModel` enforces an extra freeze during live preference adoption. It applies any stricter weekly limit immediately, yet ignores external attempts to disable automatic enforcement or raise weekly limits until the lockout period ends.

### Overrides stay in the Mac app

Once Curfew enters a lockout, getting back in early requires walking through a deliberate cooling-off period, typing a reason, and holding the confirmation button on the lockout screen.

`curfew-ctl override` never unlocks your Mac and never queues an override request for a future click. It always fails and tells you to use the lockout screen in the Mac app so no shell alias or script can turn a reflective pause into a single-keystroke escape hatch.

### Protected work delays lockout, never unlocks

Automated builds, deployments, and test suites can register a protected-work lease (`curfew-ctl work claim`) to temporarily postpone an upcoming lockout while the job finishes.

Protected work carries two strict limits. First, every claim expires automatically at a bounded lease ceiling unless renewed under the same claim ID, and cumulative deferral hits a hard maximum cap. Second, protected work only defers curfew before lock starts—it never unlocks a Mac that is already in a lockout.

### Emergency recovery (break-glass)

When Curfew misbehaves—for instance, if a pending system shutdown fails to cancel or enforcement stalls while you are locked out—`sudo curfew-ctl break-glass` gives you an emergency exit path that works locally or over SSH.

Break-glass targets the currently signed-in console user rather than the shell environment's `HOME`. It records a private recovery file, suspends destructive background shutdown enforcement, and attempts to cancel any scheduled power-off. The display stays locked: break-glass stops unwanted shutdowns during emergencies instead of unlocking the screen.

### Safe defaults for writes

Write commands avoid surprising interactive callers and silent failures in scripts. Installing shell integration (`setup`) and cleaning old queue records (`request prune`) preview what they would change by default and require `--apply` before touching files. Schedule changes (`schedule set`) and applied queue pruning prompt `[y/N]` on an interactive terminal and reject unattended scripts unless `--yes` is passed explicitly. Every mutating command supports `--dry-run` so you can inspect effects before anything writes to disk.

## Where to go next

Curfew keeps other documentation quadrants in separate places so each doc stays focused on one job:

- **Command reference and error lookup:** Run `curfew-ctl --help`, `curfew-ctl <command> --help`, or `curfew-ctl explain <code>`.
- **Cross-product CLI standard:** Read the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md) for flag, JSON, exit-code, color, paging, and signal rules.
- **How to install or uninstall `curfew-ctl`:** See [cli-installation.md](cli-installation.md) for Homebrew setup, PATH updates, and signed-release checks.
- **Protected-work locking and root break-glass internals:** See [cli-work-recovery.md](cli-work-recovery.md).
- **Extension request durability across restarts:** See [cli-request-recovery.md](cli-request-recovery.md).
- **Codebase map and module boundaries:** See [ARCHITECTURE.md](ARCHITECTURE.md).
