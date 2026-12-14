# curfew-ctl CLI behavior

Curfew maintainers and script authors use this reference when working with `curfew-ctl`, Curfew's beta command-line tool for reading status and logs, editing schedules, queuing approval requests, managing work claims, and issuing emergency recovery releases. Cross-product conventions such as global flags, terminal wrapping, color, paging, and signal handling live in the [Studio CLI standard](https://github.com/TheHypertextStudio/product-standards/blob/main/docs/cli.md).

## Core rules

`curfew-ctl` shares one source of truth with the Mac app. It reads and writes Curfew's canonical macOS locations (`~/Library/Application Support/Curfew/` and the `studio.hypertext.curfew` preferences suite, or Studio Dev equivalents when `CURFEW_FLAVOR` selects dev) instead of keeping CLI-only state. When durable schedule data is corrupt or unreadable, `CurfewSettingsStore.production().loadChecked()` fails with exit `65` rather than falling back to defaults. Original files stay untouched.

Anti-bypass rules hold from the terminal. `override` always fails with exit `64` and directs callers to the Mac app because overrides require the app's lockout confirmation flow. Looser schedules and raised weekly limits wait out their cooldown, turning off enforcement or raising limits during a lockout waits until unlock, and `break-glass` stays a separate emergency shutdown release rather than an unlock.

Write commands keep safe defaults. `setup` and `request prune` preview by default and write only with `--apply`. `schedule set` and `request prune --apply` ask for `[y/N]` confirmation on an interactive terminal and require `--yes` in scripts. Every mutating command supports `--dry-run` (`-n`) and `--json`.

## How CLI edits reach the running app

Schedule edits via `schedule set` update rules through `ScheduleEdit` and write `local-schedule.json` with conflict detection. If another writer saves a schedule change first, the commit fails with exit `75` (`state.changed`). On its next 1 Hz tick, `CurfewAppModel` detects the updated schedule stamp, reloads the schedule and pending change, and records any new pending change in the audit log under the `.cli` actor.

Non-schedule preferences share `UserDefaults` and coordinate through `ExternalPreferencesCoordinator` (`external-preferences.stamp`). `curfew-ctl` does not write those preferences directly today, yet `CurfewAppModel` watches the stamp on every tick so external preference writers take effect without an app restart. When the stamp token changes, `CurfewAppModel` reloads reflection, Sunrise, appearance, consent, and weekly-limit settings. During lockout, stricter weekly limits apply right away while disabling automatic schedule consent, raised limits, and pending limit raises wait until unlock.

This sequence diagram shows how external writes reach the running app:

```mermaid
sequenceDiagram
    participant Writer as External writer (curfew-ctl)
    participant Store as Shared disk & UserDefaults
    participant App as CurfewAppModel (1 Hz tick)

    Writer->>Store: Commit local-schedule.json (fails 75 on conflict)
    App->>Store: Poll schedule stamp and reload on change

    Writer->>Store: Write UserDefaults and stamp external-preferences.stamp
    App->>Store: Poll stamp token and reload non-schedule settings
```

## Curfew-specific contract

### Output and durations

With `--json`, `curfew-ctl` prints a single-line object on stdout starting with `"schema_version":1` and `"status":"ok"` (or `"blocked"` for exits `69` and `77` and `"error"` for other failures). Commands whose own payload carries a `status` key—such as `request status` reporting `pending`, `approved`, `denied`, or `not_found`—move that domain value to `request_status`.

JSON durations use integer seconds (`remaining_seconds`, `seconds`, `duration_seconds`, `maximum_deferral_seconds`, `hours_limit_seconds`, `lease_seconds`) and fail with exit `65` if saved minute values overflow. Run `curfew-ctl --help`, `curfew-ctl <command> --help`, or `curfew-ctl explain <code>` for the live flag and error-code reference.

### Exit codes scripts branch on

| Exit | Code(s)                                                                    | Meaning                                                                                  |
| ---- | -------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `0`  | —                                                                          | Command succeeded (including `--help` and `--version`).                                  |
| `64` | `usage.invalid_arguments`, `request.identity_conflict`                     | Invalid command, flag, or value, or reused request ID for a different action.            |
| `65` | `data.invalid_state`                                                       | Corrupt settings, malformed audit log, unsafe store file, or duration overflow.          |
| `69` | `state.unavailable`, `approval.integration_disabled`, `request.queue_full` | Setup incomplete, hours-limit weekday edit attempted, local requests off, or queue full. |
| `75` | `state.changed`                                                            | Another process modified `local-schedule.json` before `schedule set` committed.          |
| `77` | `permission.denied`                                                        | Operating system denied file read or write permission.                                   |
| `70` | `internal.unexpected`                                                      | Unexpected failure. `curfew-ctl` writes a private support log and prints its path.       |

### Verification gaps

In-process unit suites verify command parsing, JSON envelopes, duration conversion, error classification, terminal wrapping, paging, interruption state, and live app adoption against temporary stores. No subprocess or pseudo-terminal test suite exists for `curfew-ctl` today. Loading generated shell completions in live `bash`, `zsh`, and `fish` shells, real TTY signal delivery, and reading the version from a signed `.app` bundle require separate verification against the built binary.
