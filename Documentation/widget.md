# Desktop widget and Control Center control

The Curfew desktop widget shows the time left until curfew, the curfew time,
and a full-bleed Horizon sky above a dark horizon ground band. Both the sky
and ground are drawn with pure SwiftUI vector shapes from
`CurfewAtmosphere.HorizonPalette`, mirroring the palette chosen in Settings
(`Sundown`, `Desert`, or `Polar`). Concentric stepped light bands radiate from
the sun or crescent moon as the waking day progresses:

- During active `working` hours, the sky shifts from bright daylight into a
  warm last-hour palette as the sun descends toward the horizon.
- During the `warning` window, the sky deepens into dusk and the sun rests on
  and slips behind the horizon line.
- When an hours-based countdown is idle, a quiet "Paused" pill appears in the
  upper-leading sky while the remaining `H:MM` holds steady.
- While locked, the sky turns starry night with an even-odd crescent moon, the
  headline says "That's the day.", and the ground names the unlock time.
- While an override or release keeps the Mac unlocked past curfew without
  re-locking tonight, a warm open twilight sky shows "Unlocked" and names when
  it ends.
- On a day off, a bright high-sun sky with an outer sunlit ring says "Day off"
  and "No curfew today."

In macOS tinted, clear, and monochrome desktop widget modes, the widget
switches to a translucent horizon with muted concentric rings, `.secondary`
ground copy, and `.widgetAccentable()` highlights on the countdown and
celestial body.

The Control Center control reads the same forecast, opens Curfew when tapped,
and applies a subtle phase-aware tint (warm ember while working or warning,
indigo while locked, and warm gold when released or on a day off). It displays
a live countdown during active working and warning windows, "Locked" while
locked, "Unlocked" during a release past curfew, and "Day off" on a day off.

## How the timeline stays live and lean

`CurfewWidgetForecast` says what the widget shows at any moment, and
`CurfewWidgetTimeline` samples it into entries. Both are free of WidgetKit, so
`CurfewWidgetTimelineTests` covers them directly.

During active `working` and `warning` windows, `CurfewWidgetFace` and
`CurfewControlWidget` render the countdown with SwiftUI's native
`Text(timerInterval:countsDown:showsHours:)`. WidgetKit advances that text
between timeline entries without needing a snapshot for every minute.

Because the countdown stays live natively, `CurfewWidgetTimeline` emits entries
only at:

- `now`
- Coarse 15-minute steps during `working` hours (moving the sun smoothly)
- Coarse 5-minute steps during the `warning` window
- Exact phase boundaries (warning start, curfew lock, unlock, release end, and
  day-off midnight)

A full 24-hour timeline fits well under 100 entries instead of archiving about
1,450 per-minute snapshots. `CurfewWidgetSky` uses pure SwiftUI vector shapes
(`Circle`, `Rectangle`, `Capsule`, and custom `Path` shapes) instead of `Canvas`
or raster bitmaps so each entry archives quickly and stays sharp at any scale.
The widget uses `.contentMarginsDisabled()` so `.containerBackground(for: .widget)`
aligns edge-to-edge with the 72% sky / 28% ground split of `CurfewWidgetFace`.
WidgetKit asks for a new timeline after six hours, leaving a wide margin inside
the 24-hour horizon.

## Overrides, releases, and hours-mode idle pause

The live state snapshot carries three optional fields added for accuracy,
budget discipline, and theme consistency:

- `palette`: The sky palette selected in Settings (`sundown`, `warmAmber` for
  Desert, or `coolTwilight` for Polar). `handleRestAppearanceChange(from:)`
  republishes whenever the palette changes, and `WidgetPublication.drawsLike(_:)`
  triggers a desktop timeline reload when it differs. Legacy snapshots missing
  `palette` decode as `sundown`.

- `overrideUntil`: When an override, break-glass unlock, or morning release
  keeps the Mac unlocked past scheduled unlock without re-locking tonight,
  `CurfewWidgetForecast` returns the `released` phase until `overrideUntil`
  instead of falling back to the raw schedule and showing "That's the day."
  Legacy snapshots missing `overrideUntil` that report `working` past curfew
  inside the lock window also stay `released` until scheduled unlock.
- `isCountdownPaused`: When a user is idle in `hours` or `combined` mode with
  an hours-bound deadline (`state.trigger == .hours`) and no active release
  override, the remaining work minutes stop decreasing. The widget pauses the
  live timer and holds the exact static `H:MM` remaining count while idle, and
  `CurfewWidgetTimeline` skips coarse steps until unlock. While paused,
  `WidgetPublication.drawsLike(_:)` ignores the projected deadline shifting
  forward by 60 seconds per idle minute, eliminating daily budget burn. When
  the user returns from idle, `isCountdownPaused` flips back to `false` and a
  single reload restores the live countdown.

All three fields default cleanly during JSON decoding, so older snapshots
remain readable.

## How the app keeps the widget and control current

`WidgetMirror` in the app owns every write to the App Group files and every
WidgetKit or Control Center reload. At launch, `AppCoordinator` starts
enforcement before `beginDisplayClock()`, so Curfew publishes once at startup
instead of firing a disarmed reload milliseconds before the armed one.

`WidgetMirrorSink` separates `reloadTimelines()` from `reloadControls()`.
`WidgetPublication.drawsLike(_:)` gates desktop timeline reloads on schedule,
warning intervals, phase, arming, day, time zone, deadline, `overrideUntil`,
and `isCountdownPaused`. `WidgetPublication.controlDrawsLike(_:)` also checks
`minutesRemaining` so Control Center refreshes on minute boundaries when
needed without spending desktop timeline reload budget.

The mirror also republishes after the Mac wakes and after clock or time zone
changes.

## Upgrade handoff and LaunchServices duplicates

An in-place app update (such as Sparkle replacing `/Applications/Curfew.app`)
can leave an older `CurfewWidget` extension process running while
LaunchServices still knows older bundle versions. That mismatch causes
`chronod` to fail reloads with `bundleStubNotSupported` and disable
placeholder reloads for 24 hours, freezing the widget once its cached timeline
expires.

`WidgetUpgradeCoordinator` handles both sides:

- Before Sparkle relaunches for an update, `CurfewUpdaterDelegate` implements
  `updaterWillRelaunchApplication(_:)` and stops resident widget extension
  processes for this flavor.
- On launch after a bundle version change, `reconcileAfterLaunchIfNeeded()`
  re-registers the parent `.app` bundle via `LSRegisterURL` (never the
  `.appex`, which LaunchServices rejects with `-10811`), stops any stale
  widget extension process, requests fresh widget and control reloads, and
  saves the reconciled version.
- On every launch, it checks `NSWorkspace.shared.urlsForApplications(withBundleIdentifier:)`
  and logs a warning listing any duplicate app copies registered in
  LaunchServices.

## The 0.0.25 "15:00" bug

Through 0.0.25 the provider wrote one entry for now, entries every 15 minutes
for the next two hours, and entries at the warning stages in the last 30
minutes. It set the reload for 15 minutes after the last of those, which was
after curfew. A timeline built at the 5:00 AM unlock therefore held its 7:00 AM
entry ("15:00") until 9:30 PM. 0.0.26–0.5.4 emitted one entry per minute for
24 hours. The timeline now uses native live countdowns with coarse sun steps
and exact phase boundaries.

## Risk and rollback

The desktop widget reloads only when what it draws changes, and `hours`-mode
idle no longer consumes a reload per idle minute. The live-state JSON gains optional `overrideUntil`, `isCountdownPaused`, and
`palette` fields that older widgets ignore and new widgets default safely when
absent. To roll back, revert the
branch commits.
