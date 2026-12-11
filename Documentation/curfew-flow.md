# The Curfew Flow

This document is for Curfew maintainers changing the sequence of full-screen
surfaces. Preserve the distinction between optional reflections and lockout
enforcement.

## Definition

The **Curfew Flow** is the ordered sequence of start reflection, work session,
warnings, lockout with an optional end reflection, and optional shutdown.
Reflections can be skipped. The lockout schedule applies whether or not a
reflection is answered.

```
START REFLECTION   WORK SESSION       WARNINGS              LOCKOUT              SHUTDOWN
optional        →  normal use      →  T-30 through T-1   →  full-screen       →   optional
full-screen                           notifications,       overlay with         application
reflection                            dimming, timer       optional end         termination and
                                                           reflection           shutdown
```

The backgrounds use sunrise and dusk sky visuals. Those visuals do not imply
that a work session starts in the morning or that lockout begins at night.

## Phases

### 1. Start reflection (reflection gate)

At the day's first session (the transition into the `.working` phase, i.e. the
daily unlock, or the first launch of a working day with the morning
unanswered), Curfew opens **Sunrise** in an ordinary window. The window sits at
the normal level, activates like any app window, and can be moved, hidden,
switched away from or closed. Closing it counts as _Skip_, and the gate does not
prompt again that day. The user answers a short, configurable set of steps. It
is _not_ enforcement: there is no key interception, no respawn, no shutdown
coupling, and nothing covers the screen.

Surface: `ReflectionWindowView` in the window owned by
`ReflectionWindowController`. An evening close-out left unfinished at unlock
continues in the same window.

Curfew never covers the screen while the Mac is the person's to use. One
arbiter, `OverlayPlan`, decides each tick what is presented: nothing, the
click-through warning, or the lockout, plus at most one reflection window when
no overlay is up. Only a lockout this build is enforcing may create the
covering, input-capturing windows, and `OverlayCoordinator` refuses to create
them otherwise.

### 2. Work session

The user can use the Mac normally. The enforcement engine ticks once per
second and tracks elapsed time or active minutes toward lockout.

### 3. Warnings

From T-30 down to T-0, Curfew escalates: a deepening dim overlay, a floating
countdown timer in the last minutes, and system notifications. The user may
use an **extension** (hold-to-confirm) to delay lockout.

Surfaces: `OverlayCoordinator` warning + timer windows, `WarningStage`.

### 4. Lockout and end reflection (reflection gate)

At T-0 the **lockout overlay** takes over every display at `.screenSaver`
level, covering the desktop. Curfew blocks ⌘⇥ / ⌘Q / ⌘⌥Esc when Accessibility
access is granted. It shows the time,
a lockout message, the unlock time, and the **override** flow.

When the evening reflection gate is enabled and unresolved for the day, the
**evening reflection** is presented _inside_ this lockout screen as the
optional end reflection, rather than before lockout. It is
**non-blocking**: saving or skipping it never delays or weakens enforcement;
the clock and override flow remain below it.

Surfaces: `LockoutScreenView` + `EveningReflectionCard`, `LockoutBackgroundView`,
`LockoutKeyInterceptor`.

### 5. Optional shutdown

If auto-shutdown is enabled, Curfew requests application termination and
shutdown after a configurable delay. Protected apps skip Curfew's termination
step but still stop at shutdown. Active work claims or detected work can delay
these actions within the configured limit. The privileged daemon keeps the
deadline armed across force-kill / reboot.

## Reflection gates

The two reflection gates prompt at the start of a session and when lockout
begins:

| Gate             | When                         | Surface                   | Placement decision               |
| ---------------- | ---------------------------- | ------------------------- | -------------------------------- |
| Start reflection | day's first session (unlock) | ordinary Sunrise window   | closing it skips                 |
| End reflection   | lockout begins               | inside the lockout screen | optional; does not delay lockout |

Each gate prompts **at most once per day** — a saved or skipped gate is marked
resolved (`reflectionGatesResolvedToday`, reset on day rollover and seeded at
launch from the store so a relaunch does not prompt again).

### Data

- Prompts are **user-editable with defaults** (`ReflectionConfiguration`,
  seeded from `ReflectionDefaults`; edited in Journal → Prompts). Answers
  are **mixed**: free text, a 1–5 rating, or a five-point mood pick
  (`ReflectionValue` is a sum type — no struct-of-optionals).
- Reflections are stored in a dedicated SQLite store (`ReflectionStore`,
  mirroring `ActivityStore`) at `SharedPaths.reflectionDatabase`. A lightweight
  `ActivityEventKind.reflectionRecorded` marker is also written to the activity
  log (carrying the gate in `gateKind`) so timelines note _that_ a reflection
  happened without duplicating content.
- The **Journal** shows what the person did in a week, month or year: when
  they stopped against curfew, whether they did the one thing, the extra time
  they took and the reason typed for each override, and morning readiness.
  Opening a day in its "Every day" table shows that evening's timeline and
  every answer written that day. Reflections export as Markdown or JSON, and
  activity as CSV, for the period shown.

### Agent access (read-only)

Reflections are exposed read-only so assistants can use "how did the user say
the day went?" as context — never written by agents (reflections are
human-authored):

- MCP: `curfew_get_reflections` (period `today`/`week`, optional `gate`).
- CLI: `curfew-ctl reflections [--days N] [--gate morning|evening] [--json]`.

## Roadmap

- **On-device AI-generated prompts.** The prompt set is already user-editable;
  a future iteration generates/rotates prompts from the day's context (calendar,
  recent activity) using a local LLM. Surfaced as a disabled affordance in the
  Reflection settings panel today.
- **Midday check-in.** `GateKind` and the gate model already anticipate a third
  reflection moment between session start and lockout.
