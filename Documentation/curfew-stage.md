# The Curfew stage

This document is for maintainers who change what Curfew draws over the desktop: the dusk dim, the warning notice, the lock, Sunrise, or the evening close-out. Read it before adding a window, a panel, or a condition that decides whether one shows.

Everything Curfew draws over the desktop comes from one value. `CurfewBeatResolver` turns the model's state into a `CurfewBeat`, and `CurfewStage` puts that beat on every display and every Space. No other code opens, closes, or hides a stage window. A new surface is a new case or field on the beat, and the resolver decides when it applies. The windows never decide that on their own.

## Why there is one value

Curfew used to decide visibility in three places. `OverlayCoordinator.updateOverlays` ran from the enforcement tick and drew the dim and the lock. `WarningNoticeCoordinator` ran its own timers for the notice. `syncDaybreakOverlay` drew Sunrise, and each read its own flags. On 2026-12-10 at 08:53 a relaunch into an unresolved Sunrise drew a gate that was black and took no keys:

- `RestScreenView` accepts input only once its display reports itself visible (`display.isVisible`), and a missed occlusion or wake notice left the display unrevealed.
- Focus was engaged only while the lock was enforced (`isEnforcingLockout`), so Curfew never activated for Sunrise and the keyboard stayed with the app behind it.
- Helper maintenance and a disarmed Curfew run `displayTick()`, which never called `updateOverlays`, so nothing noticed the gate was wrong.

The stage fixes each of these. It follows the beat whether or not enforcement is armed, it compares what is on screen with what the beat needs every second, and it repairs any difference.

## The beats

| Beat              | When                                                      | Windows                                                       | Input                                                                                                |
| ----------------- | --------------------------------------------------------- | ------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `offstage`        | Nothing applies                                           | None                                                          | The desktop's                                                                                        |
| `dusk`            | The warning phase, while the dim or the notice shows      | A click-through dim per display, and the notice in one corner | The desktop's. The notice's buttons take clicks                                                      |
| `curfew`          | The lock is enforced and nobody stands by for it          | One opaque scene per display per Space                        | Kiosk focus (`Hold.lock`): Curfew activates, hides its ordinary windows, and blocks the app switcher |
| `sunrise`         | The morning gate is open and the day is a working day     | One opaque scene per display per Space                        | Gate focus (`Hold.gate`): Curfew activates and takes the keyboard back if it loses it                |
| `evening`         | Last night's close-out has a draft and the lock is over   | One opaque scene per display per Space                        | Gate focus                                                                                           |
| `ambient(curfew)` | The night while the screen saver handoff owns the display | The night's scene, faded out                                  | None. The saver has it                                                                               |

The resolver applies these rules in order, and the first that matches wins:

1. An enforced lock is `curfew`, with the override composer as its panel when it is open, else the evening close-out when that is pending. The handoff wraps it in `ambient`.
2. An open Sunrise gate on a working day is `sunrise`.
3. A pending close-out with a draft, once the lock is over and no temporary release applies, is `evening`.
4. The warning phase is `dusk` when the dim or a live, undismissed notice shows.
5. Anything else is `offstage`.

`dusk` and `curfew` need enforcement armed, or a demo session. A disarmed Curfew can still draw `sunrise` and `evening`, because a person who opens Curfew into an unfinished morning must still be able to finish it. That matches the old behavior, where `updateOverlays` never ran while disarmed.

The evening carried past the unlock is its own beat rather than a `curfew` beat with a panel. That keeps the rule that `curfew` appears only while the lock is enforced, which `CurfewBeatResolverTests` checks across every phase.

```mermaid
stateDiagram-v2
    [*] --> offstage
    offstage --> dusk: warning phase starts
    dusk --> offstage: extension or schedule change
    dusk --> curfew: the lock is enforced
    offstage --> curfew: the lock is enforced
    curfew --> ambient: screen saver handoff
    ambient --> curfew: the saver ends
    curfew --> sunrise: the lock ends and Sunrise opens
    curfew --> evening: the lock ends with a close-out draft
    curfew --> offstage: the lock ends
    sunrise --> evening: the gate is done and a draft waits
    sunrise --> offstage: the gate is done
    evening --> offstage: saved or skipped
```

## The stage

`CurfewStage` owns three layers, and each layer draws its windows through `CurfewStageView`, the one root every stage window hosts.

```mermaid
flowchart LR
    Model[CurfewAppModel] -->|beat| Stage[CurfewStage]
    Stage --> Backdrop[DuskBackdropLayer]
    Stage --> Notice[DuskNoticeLayer]
    Stage --> Covering[CoveringLayer]
    Covering --> Focus[LockoutFocusController]
    Covering --> Coverage[LockoutCoverageMonitor]
```

- `DuskBackdropLayer` draws `ImmersiveWarningOverlayView`, the dim that deepens each second, the T-30 and T-15 shimmer and the last minute's border, on one click-through window per display.
- `DuskNoticeLayer` draws the notice. Its auto-dismiss and expiry timers report to the model (`dismissWarningNotice`, `expireWarningNotice`), and the beat changes because of them. The notice never hides itself.
- `CoveringLayer` draws the night, Sunrise and the evening on one opaque window per display per Space. All the windows share one `LockScene`, so the arrival and the departure play once across every display.

The stage follows the model through Observation. Any change to a value the beat reads schedules one render on the main actor. The enforcement tick also calls `follow(_:)`, which renders at once, so the lock is in place before the key interceptor starts swallowing shortcuts.

The covering windows draw from `StagePresentation`, which keeps the last covering beat while the windows fade. Sunrise therefore leaves as Sunrise. It never redraws as the lock on its way out.

## Checking and repairing

After every render, and every second while anything is on stage, the stage builds a `StageReport` of what is on screen and compares it with `expectedReport` for the beat. Each display reports whether it has a dim, a notice, a covering window on the active Space, and whether that window has revealed its content. The report also says whether a covering window is key.

`StageReport.repairs(toward:)` turns each difference into one repair:

- A missing or extra window renders the beat again.
- A covering window on an awake display that is not showing its scene shows it at once.

A covering window shows its scene exactly when its display is awake. The stage reads that from the display (`CGDisplayIsAsleep`) on every render and every check. It never remembers a hidden state from a sleep, wake, session or occlusion notice, because macOS does not promise to send the notice that would end that state. The 0.0.25 gate on the Mac Studio stayed black and deaf for exactly that reason. The guarantee is that no covering window sits on an awake display without its scene for longer than one stage check. A display that is asleep shows nothing until it wakes, and then plays the arrival again. The scene takes clicks and typing whether or not its reveal has run (`RestScreenView.acceptsInput`), and a fade that is cancelled clears the black cover while the display is awake. A reveal that goes wrong can cost the arrival animation, but it cannot leave a gate that ignores input.

- A covering beat without a key window takes the keyboard back. It yields keyboard focus (and skips repair faults) while the macOS lock screen or another session owns the console, or while all displays are asleep, and takes focus back at once when the session activates or a display wakes.

Each failed check logs a fault with the attempt count and tries again a second later. The count resets once the stage matches the beat. `LockoutCoverageMonitor` still handles another app covering the lock, as [the full-screen specification](fullscreen-lockout-and-warnings.md) describes, and it runs only for `curfew`.

## Sunrise stays a gate

Sunrise covers every display and keeps the keyboard until the person finishes it or skips it under the `canSkipSunrisePage` rules. PR #197 made Sunrise a closable window. We closed it because a closable window lets a person skip the morning by accident, and the gate exists to make that a decision. We would revisit this only if people report the gate blocking work they had to do before reading it, which the override already covers at night.

## Demo states

Each beat has a demo state, so a person or a UI test can put the stage in any beat without arming enforcement:

| `CURFEW_DEMO_STATE` | Beat                                                           |
| ------------------- | -------------------------------------------------------------- |
| `rest-dusk`         | `dusk`, two minutes before curfew, with the dim and the notice |
| `rest-continuity`   | `curfew`, with the close-out                                   |
| `rest-night`        | `curfew`, quiet                                                |
| `rest-hold`         | `curfew`, with the override composer ready to hold             |
| `rest-evening`      | `evening`, after the unlock                                    |
| `rest-morning`      | `sunrise`                                                      |

Launch them with the `lockout` scenario, for example `CURFEW_DEMO_FIXTURE=1 CURFEW_DEMO_SCENARIO=lockout CURFEW_DEMO_STATE=rest-dusk`. The `overview` scenario is `offstage`.

## Tests

- `CurfewBeatResolverTests` builds every phase, every warning stage, and all 256 combinations of the eight flags the resolver reads, and checks that each yields exactly one beat and obeys the precedence above.
- `CurfewBeatModelTests` checks the model's beat for the 08:53 cold start, for resolving Sunrise, for a disarmed lock, and for an unfinished evening carrying over ahead of Sunrise.
- `CurfewStageTests` drives the stage with a fake `StageEnvironment` of two displays. It covers a relaunch into Sunrise, a gate that shows its scene at once on awake displays, a sleep or session notice that never ends, an asleep display that shows its scene when it wakes, all displays asleep or a system-owned lock-screen session yielding focus without logging repairs until wake or unlock, a stage that fails to become key three times, focus taken by another app, renders with no tick during helper maintenance, an attached display, a new Space, a departing Sunrise, and the dusk report.
- `LockoutFocusControllerTests` checks that a gate hold takes the keyboard without kiosk options, that the night arriving over a gate switches to the kiosk hold, and that engaging while focus is yielded skips activation while keeping lock kiosk options and window hiding intact.
- `DemoBeatStateTests` checks that each demo state resolves to its beat.
- `StageSnapshotTests` renders every beat through `CurfewStageView` to `build/screenshots/curfew-stage-*.png` with `just snapshot`. Dusk renders over a light and a dark desktop at T-30, T-5, T-2, T-1 and ten seconds out, with and without the notice. The covering beats render on a light and a dark system and must look the same, because a covering window always draws dark.
- `CurfewStageUITests.testStageWalksTheDay` launches each demo state in turn, checks that each covering beat has one scene per display, types an answer into Sunrise and completes the gate, and checks that the stage is empty afterward.

The parity suites for the dim, the notice and the lock (`ImmersiveWarningOverlayTests`, `DuskNoticeLayerTests`, `WarningNoticeInteractionTests`, `WarningNoticeVisibilityTests`, `FeatureBehaviorTests`, `SpaceWindowsTests`, `LockoutFocusControllerTests`, `LockSnapshotTests`) changed only by type renames.

## Open work

- The notice does not grow into the lock's scene at zero. The parity contract says the notice leaves just before zero, and the morph would break it.
- Several displays with separate Spaces, Split View, and VoiceOver on the covering beats still need checking on a signed build.
- `CurfewStageUITests` runs in CI only. Nobody has run it on a physical Mac yet.

Rolling back means reverting the stage commits. No settings or stored data changed, so an older build reads everything this one writes.
