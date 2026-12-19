# curfew-ctl

Curfew is a macOS application that enforces daily work-hour boundaries. It dims displays with escalating warnings before cutoff, locks the Mac into a full-screen rest screen at curfew, optionally runs a morning Sunrise routine at unlock, and keeps the machine locked or powers it off overnight through a background daemon.

`curfew-ctl` is Curfew's command-line interface for checking status, acting on Today, reading and exporting the Journal, editing schedules, weekly limits, and Sunrise, declaring long builds and deployments as protected work so a lockout waits for them, connecting a Mac to a Curfew account over SSH, and running emergency shutdown recovery. It follows the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md) and provides live syntax and error lookups through `curfew-ctl --help` and `curfew-ctl explain <code>`.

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

    CLI->>Store: File a Today action in today-actions.json and touch the stamp
    App->>Store: Run the action through Today's own method and record the answer
    CLI->>Store: Read the answer, or withdraw the request after 30 seconds
```

Schedule edits from `curfew-ctl schedule set` and `curfew-ctl schedule cancel` apply `ScheduleEdit` rules and write `local-schedule.json` with optimistic concurrency checks. If `Curfew.app` modifies the schedule first, the CLI fails with exit `75` (`state.changed`) instead of overwriting the concurrent edit. On its next 1 Hz tick, `CurfewAppModel` detects the updated file timestamp, reloads the schedule, and appends any new pending change to the audit log under the `.cli` actor.

Non-schedule preferences—such as Sunrise, wake timing, steps, rest appearance, automatic schedule consent, and weekly limits—live in shared `UserDefaults` and checked settings files. `curfew-ctl sunrise`, `curfew-ctl schedule auto`, `curfew-ctl limits`, and every other terminal write touch `external-preferences.stamp` through `ExternalPreferencesCoordinator` after saving, and `CurfewAppModel` reloads those values live on the next tick when the stamp token changes. Schedule writes touch the stamp as well, so every terminal write reaches the app the same way.

Terminal writes to the schedule and weekly limits act for the person at the keyboard. They do not depend on **Allow assistants on this Mac** and never enter the assistant approval queue that `curfew-mcp` requests wait in.

### Today actions

Today's actions change state that only the running app holds: the evaluated phase, this week's remaining extensions, the durable lock record, and the morning's answers. `curfew-ctl today one-thing`, `today more-time`, and `today lock` therefore never write that state themselves. Each files a request in `today-actions.json` beside the preference stamp, touches the stamp, and waits for `Curfew.app` to answer. The app answers by calling the same method its Today buttons call, so the weekly extension limit, the Call it a day gate, the lock that holds until the scheduled unlock, and the Journal entries come out identical whichever surface the person used.

A request lives for 30 seconds. The app claims a request before acting on it and skips anything older or already withdrawn. The command withdraws its own request when no answer arrives, so a lock can never fire long after the person stopped waiting for it. A request the app has already claimed stays in place, and the command waits for its answer rather than reporting that nothing changed. When the app is closed, the commands exit `69` (`state.unavailable`) without filing anything, because no process could carry the action out. A refusal from the app, such as a used-up weekly extension limit, exits `1` with the app's reason.

### Live status and saved history

Splitting persistent storage from the live `Curfew.app` loop divides what CLI read commands can report while the app is closed.

Saved schedules, weekly limits, activity events, reflections, protected-work claims, approval requests, and audit logs live on disk and remain accurate whether `Curfew.app` is running or not. Readers inspect those stores directly and fail on unreadable files rather than synthesizing empty output.

The Journal is one of those readers. `curfew-ctl journal show` and `journal export` fold the activity log, the reflection log, and the override log into one record per working day through `JournalDayBuilder`, the same builder behind the app's Journal and Today, so a day's stop time, one thing, extra time, and ratings agree everywhere. Exports go to standard output or to a new file, and an existing file is never replaced.

Live enforcement state—such as whether displays are dimmed in a warning stage, actively locked, or running with degraded protection—comes from `CurfewAppModel`. When the app is closed or its observation file is stale, `curfew-ctl status` reports that live enforcement state is unknown rather than recomputing an approximate phase from the clock, and `curfew-ctl doctor` runs read-only checks across settings, consent, app health, helper status, emergency releases, and SQLite stores.

## Enforcement and safety boundaries

Because `curfew-ctl` writes into the same store that `Curfew.app` adopts live, every boundary that guards the desktop UI applies from the terminal as well.

### Cooldowns and lockouts

Making a schedule stricter or lowering a weekly limit takes effect immediately because tightening boundaries aligns with the configured commitment. Loosening curfew times, adding a day off, or raising a weekly limit triggers a cooldown tracked by the shared policy engine. Consecutive CLI schedule edits made while a cooldown is open build on the pending schedule without resetting or shortening that wait.

The terminal reaches every part of a weekly rule that Curfew Settings does. `schedule set` changes lock and unlock times, days off, the lock trigger (`--mode time`, `hours`, or `combined`) and the work-hour limit (`--hours`, from 1 to 16). `--preset` replaces the whole week with one of the Settings presets. Each edit passes through `ScheduleEdit`, so a preset or a trigger change waits out the same cooldown as any other loosening. `schedule cancel` withdraws the waiting change and keeps the rules in force, which never loosens anything and so applies at once.

Weekly limits follow `WeeklyLimitPolicy`, the rule behind the Settings steppers, and accept the same ranges through `WeeklyLimit.allowedRange`. `limits set` lowers a limit at once and queues a raise behind the 24-hour wait. `limits cancel` withdraws waiting raises. `limits show` reports the limits in force, what remains this week, and any waiting raise. `budget` is the older name for `limits show`, and its JSON fields are a subset of what `limits show` returns.

During an active lockout, `CurfewAppModel` applies lower weekly limits right away on live preference adoption and holds waiting raises until the lockout ends. Because the locked app ignores a raise or a withdrawal saved from outside, `limits set` and `limits cancel` refuse either one while the app reports a lockout, and still accept a lower limit.

### The automatic weekly schedule

A Mac follows its saved weekly schedule only after an explicit opt-in. The Mac app offers that opt-in at first-run setup and, afterward, only in one direction: an onboarded Mac can turn the weekly schedule on but never off. `curfew-ctl schedule auto` mirrors that turn-on control and has no off switch, because an off switch in the terminal would be an escape from the schedule that the app deliberately withholds.

`schedule auto` refuses when setup is incomplete, when the weekly schedule is already on, and when a schedule change is waiting to take effect. When the saved schedule is inside a curfew window now or within the next minute, turning it on locks the Mac right away, so the command asks for confirmation or `--yes` first. The terminal judges that window by clock time alone because worked hours, extensions, and overrides live in the running app.

### People and assistants

Every human command acts for the person at the keyboard, not only the schedule and limit writes. `today`, `sunrise`, `journal`, and the rest work whether or not **Allow assistants on this Mac** is on, and they never pass through the assistant approval queue. That queue puts a person between an AI assistant and Curfew's state, and a person typing a command is already that person. Assistants use `curfew-mcp`, whose requests wait for approval in the app. `curfew-ctl extension` files the same kind of approval request and remains subject to the assistant setting, and `curfew-ctl request list` shows those requests and their decisions.

The weekly limits, cooldowns, and lockout rules still apply to people. A terminal grant of more time counts against the same weekly extension limit as the Today button, and the app refuses it once no extensions are left.

### Overrides

Ending a lockout early requires a cooling-off wait, a written reason, and holding the confirmation button on the lockout screen. `curfew-ctl override` never unlocks the Mac and never queues an override request, failing with instructions pointing to the Mac app so shell scripts and aliases cannot shortcut that friction.

### Protected work

Builds, deployments, and test runs can claim a temporary lease through `curfew-ctl work claim` to postpone an approaching lockout. Leases expire automatically at a bounded ceiling unless renewed under the same claim ID, cumulative deferral hits a hard limit, and protected work never unlocks a Mac that is already in a lockout.

Task-based browser enforcement is related but separate. `curfew-ctl work policy` shows the saved destination mappings and the live policy the app last gave the Chrome extension: the current Docket task, the sites it allows, any temporary grants, and an active break. It reads the policy the app settled on rather than recomputing it, so the terminal and the browser cannot disagree.

### Starting work blocks from scripts

A script, an assistant or a webhook relay can start a work block, or extend one, in three ways. All three take the same request, `WorkBlockStartRequest` in curfew-protocols' `work-block.json`. That request is a saved profile name and an end time. None of the three can end or shorten a block. Only the owner can end one early, with `sudo curfew-ctl break-glass`. Otherwise a block runs to its planned end.

1. `curfew-ctl block start --profile Snorkel --until 17:30` takes an ISO 8601 time, a time of day (the next one to come) or a length such as `+90m`. `curfew-ctl block end` exits with status 69 and points at break-glass.
2. The local MCP server offers `curfew_start_work_block` with `profile` and `until` (a UTC instant). The server offers no tool that ends or stops a block.
3. The app listens on `127.0.0.1` at a random port while it runs. It writes the address to `WorkBlocks/endpoint.json` in Curfew's Application Support folder. It accepts `POST /v1/work-blocks` with the request as JSON and `Authorization: Bearer <token>`. The token is 64 hex characters in the login keychain under the service `studio.hypertext.curfew.work-block-endpoint` (`studio.hypertext.curfew.studio.dev.work-block-endpoint` for Curfew Dev). The endpoint refuses a caller that is not on this Mac with 403, a missing or wrong token with 401, any other path with 404, and any method but POST with 405.

The CLI and the MCP server queue the request in `WorkBlocks/Inbox` and wait up to five seconds for the app's answer. If the app is not running, the request stays queued, and the app applies it at launch. Every route checks the same things. The profile must exist, the end must be in the future, and a block started this way may run at most 12 hours. A repeat request for the same profile extends that block when its end is later and changes nothing when it is earlier. Each route answers `started`, `extended` or `unchanged`, along with the block's end.

A Docket webhook can use the endpoint through a small local relay when Docket can call one. This example starts a block for the task's profile until the task's due time:

```sh
endpoint=$(jq -r .url "$HOME/Library/Application Support/Curfew/WorkBlocks/endpoint.json")
token=$(security find-generic-password -s studio.hypertext.curfew.work-block-endpoint -a bearer-token -w)
curl -sS "$endpoint" -H "Authorization: Bearer $token" -H 'Content-Type: application/json' \
  -d '{"schemaVersion":"work-block-start/1","profile":"Snorkel","until":"2027-01-15T22:00:00Z"}'
```

The first time `security` reads the token, macOS asks you to allow it.

### Break-glass recovery

When enforcement stalls or a pending system shutdown fails to cancel during a lockout, `sudo curfew-ctl break-glass` recovers the session locally or over SSH. It targets the signed-in console user rather than shell `HOME`, writes a private recovery record, suspends destructive background shutdown enforcement, and attempts to cancel any scheduled power-off. The display stays locked so break-glass stops unwanted shutdowns without becoming an unlock shortcut.

### Write confirmation

Commands that install system state or remove records default to safe previews. `curfew-ctl setup` and `curfew-ctl request prune` report planned changes without touching disk unless `--apply` is passed. `curfew-ctl schedule set`, `curfew-ctl today lock`, and applied pruning ask for `[y/N]` confirmation on an interactive terminal and require `--yes` in unattended scripts, and mutating commands accept `--dry-run` (`-n`).

`today lock` carries the confirmation because it is the one Today action that cannot be taken back from a terminal. Ending a lock early takes an override on the lock screen, with its wait, written reason, and held button, so a mistyped command would otherwise cost an evening.

### Account enrollment

Connecting a Mac to a Curfew account creates device keys in the Keychain, runs an OAuth approval, and sometimes asks for a Recovery Key. `curfew-ctl account enroll` reimplements none of that. It hands the terminal to the app bundled with it, `Curfew.app/Contents/MacOS/Curfew --ssh-enroll`, which prints a link to approve on another Mac, reads secrets from the terminal rather than from arguments, and signals a running app to adopt the connection. The command therefore needs an interactive terminal, such as `ssh -t`, and the copy of `curfew-ctl` installed inside `Curfew.app`. `curfew-ctl account status` reads the saved connection without touching the Keychain.

## Help, errors, and exit statuses

The command tree in `curfew-ctl` is the only source of its help. Every `--help` page opens with examples of the command being read rather than of its parent, so `sunrise steps set --help` shows a step being moved instead of the general Sunrise examples. The page then repeats the command's own description. A group that runs a default subcommand says so in a sentence built from that subcommand's description, so `curfew-ctl limits --help` states that running `limits` alone shows weekly limits and cannot drift from what `limits show` does. Settings shows the same one-line summary of the command line that `curfew-ctl --help` shows, because both read it from `CLIInstallation`.

On a terminal, messages, errors and help wrap to the terminal width, the way the Studio CLI standard sets it (`COLUMNS`, then the terminal, then 80). Curfew never wraps wider than 80 columns, because long lines are hard to read in a wide window. A wrap never splits a word, a path, a link or a `curfew-ctl` command named in a sentence, and an indented command line stays whole so it can be copied. Output to a pipe or a file, and every `--json` result, is never wrapped.

Every failure carries a stable code and an exit status from the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md). `curfew-ctl explain <code>` describes one code, and `curfew-ctl explain --help` lists every code with its status, so a script author never has to read the source to learn what an exit status means.

| Code                            | Exit | Cause                                                                                                                              |
| ------------------------------- | ---- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `state.operation_failed`        | 1    | Curfew refused the action or could not finish it, such as a Today request after the weekly limit is used up.                       |
| `usage.invalid_arguments`       | 64   | A command, flag, or value is invalid.                                                                                              |
| `request.identity_conflict`     | 64   | A request ID was reused for a different action.                                                                                    |
| `data.invalid_state`            | 65   | Saved state is unreadable or unsafe to read, and the original files are left intact.                                               |
| `state.unavailable`             | 69   | Curfew cannot act now because the app is closed, setup is incomplete, the Mac is locked, or the command runs outside `Curfew.app`. |
| `approval.integration_disabled` | 69   | `curfew-ctl extension` needs **Allow assistants on this Mac**.                                                                     |
| `request.queue_full`            | 69   | The approval queue reached its size limit.                                                                                         |
| `internal.unexpected`           | 70   | The command failed unexpectedly.                                                                                                   |
| `state.changed`                 | 75   | `Curfew.app` saved the schedule while the command was editing it.                                                                  |
| `permission.denied`             | 77   | The account cannot read or write a required file.                                                                                  |

`curfew-ctl --version` reports the `CFBundleShortVersionString` of the `Curfew.app` that contains it, so the command and the app always report the same release. A build outside an app bundle, such as `swift run curfew-ctl`, reports `0.0.0-dev`.

The command line left beta once every command in this document had help, examples, and error codes that match its behavior, and the help, user guide, and Settings copy dropped the beta label together.

## Related documents

- Cross-product CLI flags, JSON format, color, paging, and exit codes: [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md)
- Live command syntax and error codes: `curfew-ctl --help`, `curfew-ctl <command> --help`, and `curfew-ctl explain <code>`
- Installing and uninstalling via Homebrew or Settings: [cli-installation.md](cli-installation.md)
- Protected-work locking and root break-glass recovery mechanics: [cli-work-recovery.md](cli-work-recovery.md)
- Extension request receipt recovery across restarts: [cli-request-recovery.md](cli-request-recovery.md)
- Repository modules and package layout: [ARCHITECTURE.md](ARCHITECTURE.md)
