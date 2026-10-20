# Curfew

**Schedule warnings, lockout, and optional shutdown for your Mac.** Set work hours for each day or choose an hours-based limit. Curfew warns you before lockout, then covers the desktop with a full-screen overlay.

Curfew blocks selected keyboard shortcuts when Accessibility access is granted. A user with terminal access can bypass the lockout.

Curfew is the first product from [Hypertext Studio](https://hypertext.studio), a product design lab working under the motto *mens et manus* — mind and hand.

---

## What it does

### Today (v0.1) — schedules, warnings, and lockout

- **Weekly schedule** with per-day work-end/resume times, day-off support, hours-based modes, and three editable presets (9-to-5, Startup Hours, Half Day).
- **Graduated warnings** at T-30, T-15, T-5, T-2, T-1 with configurable intervals and per-stage notifications.
- **Full-screen lockout** across every display and Space, with keyboard-shortcut interception (⌘⇥, ⌘Q, ⌘⌥Esc, …).
- **Extension budget** — 3 × 15 min per week, hold-to-confirm to prevent accidental use.
- **Overrides** — 2 × 30 min per week, 50-character minimum reason, three-second hold, persistent log.
- **Optional auto-shutdown** after lockout with retry-once semantics.
- **This Week retrospective** — days with lockout, extensions/overrides used, consecutive days with lockout.
- **`curfew-ctl` CLI** — scriptable access to every status/override/budget operation. See [`curfew-ctl` usage](#curfew-ctl) below.
- **`curfew-mcp` MCP server** — AI assistants can read Curfew status and request an extension or schedule change. See [MCP setup](#mcp-setup) below.
- **User-confirmed reflections** — optional reflections at the start of a session and when lockout begins use user-editable prompts, stay on the Mac, and are available to AI only through read-only MCP/CLI access.
- **Menu bar quick access** + first-launch onboarding.

Deferred Pro surfaces stay conservative in default/debug builds until their
signed-release entitlement and provisioning path has been validated.

### Near term (v0.2) — stronger enforcement
- Privileged helper via `SMAppService` (packaging landed; signed install/recovery validation still required).
- Localization, Sparkle autoupdate.

### Near term — reflection depth
Start and end reflections are available now. Midday check-ins and on-device AI-generated prompt suggestions remain future work; agents will never write a user's reflections.

---

## MCP setup

`curfew-mcp` is a stdio MCP server bundled with Curfew. It lets AI assistants read your enforcement state and request extensions or schedule changes under your configured consent policy.

**Available tools:**

| Tool | Type | What it does |
|------|------|------|
| `curfew_status` | read | Current phase, time remaining, override state |
| `curfew_schedule` | read | Full weekly schedule |
| `curfew_budget` | read | Extensions and overrides remaining this week |
| `curfew_activity` | read | Recent activity log entries |
| `curfew_get_time_remaining` | read | Compact `{ minutes, phase, mode, trigger }` payload |
| `curfew_get_weekly_summary` | read | Device-attributed weekly rollup |
| `curfew_get_reflections` | read | User-authored reflections only; agents cannot write them |
| `curfew_request_extension` | write* | Ask for a time extension |
| `curfew_set_schedule` | write* | Update a single weekday (cannot weaken today without cooldown) |
| `curfew_request_status` | read | Poll a queued write request for approval/denial |
| `curfew_declare_work` | write | Delay application termination and shutdown within the configured limit; keep the lockout schedule unchanged |
| `curfew_release_work` | write | Release a work claim early |

Two transports: stdio (default, used by Claude Desktop) and loopback-only Streamable HTTP on `127.0.0.1:9847` (opt-in, Settings → Advanced).

\* Write operations queue for user approval by default (configurable in Settings → Integrations → Requests from local AI assistants). `curfew_declare_work` and `curfew_release_work` are the exception: claims postpone application termination and shutdown without unlocking the display or moving lockout. Claims apply immediately, expire on their own, and cannot delay shutdown beyond the configured limit. Turn them off in Settings → Protected Work. See [`Documentation/protected-work.md`](Documentation/protected-work.md).

**Add to Claude Desktop:**

Open Curfew → Settings → Integrations and turn on **Allow local AI assistants**. Choose **Add to Claude Desktop**, then restart Claude Desktop. Use **Copy Configuration** when configuring another compatible desktop app.

Or manually:

```json
{
  "mcpServers": {
    "curfew": {
      "command": "/Applications/Curfew.app/Contents/Resources/curfew-mcp",
      "args": []
    }
  }
}
```

Restart Claude Desktop. Run `curfew_status` to verify.

---

## `curfew-ctl`

Command-line interface for scripting and power users.

```bash
# Current enforcement phase, time remaining, active override
curfew-ctl status
curfew-ctl status --json

# This week's schedule
curfew-ctl schedule show

# Extension and override budgets
curfew-ctl budget

# Recent activity log
curfew-ctl activity
curfew-ctl activity --days 7

# Request an override (prompts for confirmation)
curfew-ctl override --reason "shipping a fix, need 30 more minutes"

# Delay application termination and shutdown for a long-running job
curfew-ctl work claim --label "nightly build" --minutes 15
curfew-ctl work list
curfew-ctl work release <claim-id>

# Suspend application termination and shutdown for this lockout and
# cancel a /sbin/shutdown the privileged daemon already issued. Works over SSH.
sudo curfew-ctl break-glass --reason "daemon fired mid agent run; investigating"
```

The lockout overlay does not stop background processes. Curfew skips its
application-termination step for configured protected apps. Those apps still
stop when the Mac shuts down. Live work detection and declared claims can delay
application termination and shutdown within the configured limit. Run
`break-glass` with `sudo` to cancel a pending shutdown from the privileged daemon.
Read
[`Documentation/protected-work.md`](Documentation/protected-work.md) before
installing that daemon.

`curfew-ctl` is bundled at `Curfew.app/Contents/Resources/curfew-ctl`. Add it to your `$PATH`:

```bash
ln -s /Applications/Curfew.app/Contents/Resources/curfew-ctl /usr/local/bin/curfew-ctl
```

---

## Curfew Pro

Pro adds features with ongoing infrastructure cost. Upgrade at [curfew.hypertext.studio](https://curfew.hypertext.studio).

| Feature | Free | Pro |
|---------|------|-----|
| Schedule, warnings, lockout | ✓ | ✓ |
| Extension / override budgets | ✓ | ✓ |
| This Week retrospective | ✓ | ✓ |
| `curfew-ctl` CLI | ✓ | ✓ |
| `curfew-mcp` MCP server | ✓ | ✓ |
| **CloudKit multi-device sync** | — | Not enabled until production container validation |
| **WidgetKit widgets** | — | Not enabled until signed-release validation |
| **Calendar integration** | — | Not enabled until signed-release validation |

Pricing: **$20 flat**. License key is verified offline via Ed25519 — no account required after purchase.

---

## Install & run

Requires **macOS 26+** and **Xcode 26+** (Swift 6). The first release is
Tahoe-only; supporting earlier macOS versions is a deliberate future product
and compatibility decision.

```bash
git clone https://github.com/TheHypertextStudio/curfew
cd curfew
open Curfew.xcodeproj
```

Press ⌘R to run. First launch opens Getting Started, which walks through schedule, budgets, and permissions.

**Debug launches leave enforcement disarmed by default** — enforcement stays disarmed unless you set `CURFEW_ENABLE_ENFORCEMENT=1`. Release builds arm on launch.

Release-only validation for shutdown, WidgetKit, the privileged helper, and
CloudKit is documented in [`Documentation/RELEASE.md`](Documentation/RELEASE.md).

---

## Development

This repo uses [`just`](https://github.com/casey/just) as a command runner — a simpler `make` that lets you run every common task without invoking `xcodebuild` directly.

```bash
brew install just swiftlint swiftformat
just --list       # show all recipes
just check        # format + lint + tests + Debug build (CI gate)
just test         # unit suite only
just format       # apply SwiftFormat in place
just dev          # build + launch
just kill         # kill any running Curfew process
```

`just check` is the full ship-gate — same command CI runs on every push. All PRs must pass it.

Contributor expectations and the TDD workflow live in [`AGENTS.md`](AGENTS.md).

---

## Architecture

```
Sources/CurfewKit/   Pure domain logic, storage, settings, and MCP queue types —
                     schedule engine, budget tracker, warning stages, override policy,
                     activity store. No UI; covered by unit tests. Auto-compiled into
                     the SPM library, the Xcode app + widget targets, and all three
                     CLI executables.

Curfew/Core/Features/  App-only features that depend on Apple frameworks —
                       IdleWatcher, LicenseGate, CalendarMonitor, CloudKit sync.

Curfew/App/      @MainActor app model, routing, overlay coordinator, key interceptor,
                 shutdown workflow, notification bridge, MCP request monitor.

Curfew/UI/       SwiftUI views — main window, settings, lockout overlay, onboarding.

CurfewWidget/    WidgetKit extension. Compiles the Domain/Storage/Settings subsets
                 of CurfewKit; signed release/App Group validation still requires
                 a provisioned build.

Sources/
  curfew-ctl/    ArgumentParser CLI — reads shared storage; enqueues override requests.
  curfew-mcp/    MCP server (stdio transport, JSON-RPC 2.0).
  curfew-daemon/ Root-enforced shutdown when the app dies mid-lockout.

CurfewTests/     Unit tests for CurfewKit modules and app model behavior.
```

Each directory has a `*-module.md` summary and every type carries doc comments.

---

## License

[MIT](LICENSE) © Hypertext Studio.

Bug reports, design critique, and pull requests are welcome — open an issue.
