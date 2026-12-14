# curfew-ctl

Curfew is a macOS application that enforces daily work-hour boundaries. It dims displays with escalating warnings before cutoff, locks the Mac into a full-screen rest screen at curfew, optionally runs a morning Sunrise routine at unlock, and keeps the machine locked or powers it off overnight through a background daemon.

`curfew-ctl` is Curfew's beta command-line interface for checking status, inspecting activity and reflections, requesting extensions, editing future schedules, wrapping long builds in temporary protection leases, and running emergency shutdown recovery. It follows the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md) and provides live syntax and error lookups through `curfew-ctl --help` and `curfew-ctl explain <code>`.

## The Curfew system

Four local components run on a Mac with Curfew installed, and each owns a distinct part of enforcement and control.

`Curfew.app` is the primary desktop application. It evaluates the schedule every second, draws warning notices, full-screen lockout displays, and Sunrise prompts, and hosts hold-to-confirm controls that add deliberate friction when a user tries to unlock early.

`curfew-ctl` is the terminal interface for shell users, scripts, and SSH administration. It runs on demand and exits after reading or updating local state rather than staying resident in the background or talking to a remote server.

`curfew-mcp` is a local Model Context Protocol server for AI assistants. Assistant tool calls route through separate approval sheets and a dedicated request queue so automated agents never receive the direct write access granted to a person at a terminal.

`curfew-daemon` is a privileged helper running as root. It enforces scheduled shutdown and deadline recovery in the background if `Curfew.app` quits mid-lockout.

Together, those components establish the central constraint for `curfew-ctl`: terminal commands must stay predictable and scriptable without creating a backdoor around rules enforced by `Curfew.app` and `curfew-daemon`.

## Coordination with the Mac app

Because `curfew-ctl`, `Curfew.app`, and `curfew-daemon` all execute on the same Mac, coordination runs through local macOS storage instead of an IPC daemon or network API.

### One local store

`curfew-ctl` and `Curfew.app` store their state in Curfew's canonical macOS locations (`~/Library/Application Support/Curfew/` and the `studio.hypertext.curfew` preferences domain, or their Studio Dev equivalents when `CURFEW_FLAVOR` selects a development build).

CLI-only config overrides such as XDG data paths are unsupported because reading a different directory from `Curfew.app` and `curfew-daemon` would let terminal output disagree with active enforcement. For the same reason, settings commands load schedules through `loadChecked()`. If saved schedule data is corrupt or unreadable, `curfew-ctl` exits `65` (`data.invalid_state`) and leaves the damaged file intact instead of falling back to defaults.

### Live adoption

Changes written from a terminal reach a running `Curfew.app` instance without requiring a restart, using two mechanisms matched to concurrency risk.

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

Schedule edits from `curfew-ctl schedule set` apply `ScheduleEdit` rules and write `local-schedule.json` with optimistic concurrency checks. If `Curfew.app` modifies the schedule first, the CLI fails with exit `75` (`state.changed`) instead of overwriting the concurrent edit. On its next 1 Hz tick, `CurfewAppModel` detects the updated file timestamp, reloads the schedule, and appends any new pending change to the audit log under the `.cli` actor.

Non-schedule preferences—such as Sunrise, wake timing, steps, rest appearance, automatic schedule consent, and weekly allowances—live in shared `UserDefaults` and checked settings files. `curfew-ctl sunrise` and other external preference writers touch `external-preferences.stamp` through `ExternalPreferencesCoordinator` after saving, and `CurfewAppModel` reloads those values live on the next tick when the stamp token changes.

### Live status and saved history

Splitting persistent storage from the live `Curfew.app` loop divides what CLI read commands can report while the app is closed.

Saved schedules, weekly allowances, activity events, reflections, protected-work claims, and audit logs live on disk and remain accurate whether `Curfew.app` is running or not. Readers inspect those stores directly and fail on unreadable files rather than synthesizing empty output.

Live enforcement state—such as whether displays are dimmed in a warning stage, actively locked, or running with degraded protection—comes from `CurfewAppModel`. When the app is closed or its observation file is stale, `curfew-ctl status` reports that live enforcement state is unknown rather than recomputing an approximate phase from the clock, and `curfew-ctl doctor` runs read-only checks across settings, consent, app health, helper status, emergency releases, and SQLite stores.

## Enforcement and safety boundaries

Because `curfew-ctl` writes into the same store that `Curfew.app` adopts live, every boundary that guards the desktop UI applies from the terminal as well.

### Cooldowns and lockouts

Making a schedule stricter or lowering a weekly limit takes effect immediately because tightening boundaries aligns with the configured commitment. Loosening curfew times, adding a day off, or raising a weekly allowance triggers a cooldown tracked by the shared policy engine. Consecutive CLI schedule edits made while a cooldown is open build on the pending schedule without resetting or shortening that wait.

During an active lockout, `CurfewAppModel` applies stricter weekly limits right away on live preference adoption. Attempts to turn off automatic enforcement or raise weekly limits wait until the lockout ends.

### Overrides

Ending a lockout early requires a cooling-off wait, a written reason, and holding the confirmation button on the lockout screen. `curfew-ctl override` never unlocks the Mac and never queues an override request, failing with instructions pointing to the Mac app so shell scripts and aliases cannot shortcut that friction.

### Protected work

Builds, deployments, and test runs can claim a temporary lease through `curfew-ctl work claim` to postpone an approaching lockout. Leases expire automatically at a bounded ceiling unless renewed under the same claim ID, cumulative deferral hits a hard limit, and protected work never unlocks a Mac that is already in a lockout.

### Break-glass recovery

When enforcement stalls or a pending system shutdown fails to cancel during a lockout, `sudo curfew-ctl break-glass` recovers the session locally or over SSH. It targets the signed-in console user rather than shell `HOME`, writes a private recovery record, suspends destructive background shutdown enforcement, and attempts to cancel any scheduled power-off. The display stays locked so break-glass stops unwanted shutdowns without becoming an unlock shortcut.

### Write confirmation

Commands that install system state or remove records default to safe previews. `curfew-ctl setup` and `curfew-ctl request prune` report planned changes without touching disk unless `--apply` is passed. `curfew-ctl schedule set` and applied pruning ask for `[y/N]` confirmation on an interactive terminal and require `--yes` in unattended scripts, and mutating commands accept `--dry-run` (`-n`).

## Related documents

- Cross-product CLI flags, JSON format, color, paging, and exit codes: [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md)
- Live command syntax and error codes: `curfew-ctl --help`, `curfew-ctl <command> --help`, and `curfew-ctl explain <code>`
- Installing and uninstalling via Homebrew or Settings: [cli-installation.md](cli-installation.md)
- Protected-work locking and root break-glass recovery mechanics: [cli-work-recovery.md](cli-work-recovery.md)
- Extension request receipt recovery across restarts: [cli-request-recovery.md](cli-request-recovery.md)
- Repository modules and package layout: [ARCHITECTURE.md](ARCHITECTURE.md)
