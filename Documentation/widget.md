# Desktop widget and Control Center control

The Curfew desktop widget shows the time left until curfew and the curfew time
over Curfew's real 14-step Horizon sky, rendered full-bleed by
`CurfewAtmosphere.HorizonRenderer` via `HorizonGeometry.fullBleedSkySize(for:)`
(matching Today and the rest screen, with no dark bottom ground bar) in the
palette chosen in Settings (`Sundown`, `Desert`, or `Polar`). `HorizonLegibility`
in `CurfewAtmosphere` is shared by Today, the menu bar status card, and the
desktop widget, quieting the field itself via `HorizonHush` before banding so
warm-white text stays readable with no gradient wash or dividing stroke on top:

- During active `working` hours, the sky shifts from daylight into the last-hour
  palette as the sun lowers along the right sky column.
- During the `warning` window, the sky deepens into dusk and the sun rests near
  the horizon line.
- When an hours-based countdown is idle, a quiet "Paused" capsule appears in
  the upper-leading sky while the remaining `H:MM` holds steady.
- While locked, the sky turns night with the real astronomical moon phase for
  that date (`HorizonMoment.moonPhaseAngle(at:)`), the headline says
  "Still up, are we?", and the line below names the unlock time. (The lock
  screen and Today view keep `VoicePack.standard.lockedHeadline` as
  "That's the day.")
- While an override or release keeps the Mac unlocked past curfew without
  re-locking tonight, a warm twilight sky shows "Unlocked" and names when it
  ends.
- On a day off, a bright high-sun sky says "Day off" and "No curfew today."

In macOS tinted, clear, and monochrome desktop widget modes, the widget drops
the sky bitmap for a translucent `.fill.tertiary` container and switches to a
clean native SF Symbol and typography hierarchy with `.widgetAccentable()`
highlights on the top symbol and countdown.

The Control Center bundle ships two controls:

- `CurfewControlWidget` reads the same forecast, opens Curfew when tapped, and
  applies a phase-aware tint (warm ember while working or warning, indigo while
  locked, and warm gold when released or on a day off). It displays a
  minute-accurate `H:MM` countdown (with no ticking seconds) during active
  working and warning windows, "Locked" while locked, "Unlocked" during a
  release past curfew, and "Day off" on a day off.
- `CurfewMoreTimeControlWidget` triggers `WidgetRequestExtensionIntent`, which
  opens Today in Curfew via the flavor-scoped `more-time` URL so the user
  confirms any extension with the app's hold-to-confirm control.

## Per-widget sky palette and interactive warning action

`CurfewWidget` uses `AppIntentConfiguration` with
`CurfewWidgetConfigurationIntent` so each desktop widget instance can follow the
app palette (`Match app`, the default) or pin any of the eight authored Horizon
palettes independently in Edit Widget: `Sundown`, `Desert`, `Polar`, `Kyoto`,
`Coast`, `Forest`, `Eclipse`, or `Aurora`.

Each desktop widget also mirrors the app's voice pack and custom locked
headline (`voice` and `customLockedHeadline` on `WidgetEnforcementSnapshot`,
defaulting to `.standard` and `nil` on legacy snapshots). In Edit Widget, users
can leave `Voice` on `Match app` or pick `Standard`, `Gentle`, `Playful`, or
`Minimal` per widget instance.

Edit Widget also exposes four visual `Style` faces (`CurfewWidgetFaceStyle`):

- `Horizon` (free default): the full-bleed 14-step banded sky.
- `Studio` (Plus): a utility face aligned with `CurfewTheme` light and dark
  canvas surfaces, SF Pro tabular figures, a plain sentence-case phase label
  paired with the phase SF Symbol, and a continuous `4pt` day-progress track.
- `Broadsheet` (Plus): an editorial serif face aligned with `CurfewTheme`
  surfaces, using an upright sentence-case phase label, whitespace, and serif
  tabular figures with no masthead wordmark or hairline rule.
- `Orbital` (Plus): a palette-derived vertical gradient with a dashed
  semicircular sundial arc where the sun or moon travels across the day.

In tinted, clear, and monochrome modes, all four faces collapse to the same
native SF Symbol and typography hierarchy with `.widgetAccentable()` accents.

## Large week-rhythm widget (`.systemLarge`)

The `.systemLarge` widget pairs the chosen face on top with a calm seven-day
curfew rhythm strip underneath (`CurfewWidgetLargeFace`). `WidgetWeekRhythmBuilder`
reads the active week from `JournalDayRecord` and `WeeklySchedule`, mapping
each day to `WidgetDayRhythm` (`respected`, `extended`, `overridden`, `today`,
`dayOff`, or `upcoming`). Legacy snapshots missing `weekRhythm` decode cleanly
as `[]`, and the Widget Gallery renders `WidgetDayRhythm.placeholderWeek`.

Each bar carries an explicit SF Symbol badge (`checkmark`, `plus`,
`exclamationmark`, `circle.fill`, `moon.zzz`, or `minus`) so meaning never
depends on color alone. The summary line reports evenings respected calmly
without streak pressure or internal terminology.

`CurfewWidgetSkyAccents` adds lightweight SwiftUI atmospheric details on the
desktop widget without modifying `HorizonSky.metallib`:

- `Eclipse` draws a glowing solar corona ring around a darkened eclipse disc
  during the `warning` window.
- `Aurora` layers soft emerald-to-violet ribbon light across the upper night
  sky, masked clear of the countdown and status lockup.
- `Forest` adds subtle warm fireflies in the mid-upper night sky.

During an active (non-paused) `warning` window, the Medium desktop widget shows
a compact "More time" capsule in the upper-trailing corner on `Horizon`,
`Studio`, and tinted mode (and bottom-trailing on `Broadsheet` and `Orbital`)
outside the summary's accessibility container so VoiceOver users can activate it
directly. Both the pill and `CurfewMoreTimeControlWidget` run
`WidgetRequestExtensionIntent`, which returns an `OpenURLIntent` for
`curfew://more-time` (`curfew-dev://more-time` in Debug). Because the widget
extension stays sandboxed with only its App Group entitlement and cannot write
directly to the host app's Application Support queue, routing through the
flavor-scoped URL keeps the sandbox narrow and avoids any auto-grant path.
`CurfewAppModel.handleIncomingURL(_:)` routes `.moreTime` to Today without
changing `extensionMinutesGrantedToday`.

## How the timeline stays minute-exact and lean

`CurfewWidgetForecast` says what the widget shows at any moment, and
`CurfewWidgetTimeline` samples it into entries. Both are free of WidgetKit, so
`CurfewWidgetTimelineTests` covers them directly.

Curfew avoids SwiftUI's `Text(timerInterval:countsDown:showsHours:)` on desktop
widgets and Control Center because WidgetKit renders ticking seconds (`49:47`,
`17:00:00`), which crowds Small widgets and breaks the calm `H:MM` display.
Instead, `CurfewWidgetFace`, its alternate faces, and `CurfewControlWidget`
render static tabular `H:MM` strings driven by a hybrid timeline:

- Exact 1-minute steps via `nextChange(after:)` for the next three hours
  (`highResolutionHorizon`), dropping minutes on the exact boundary
- Coarse fallback steps beyond three hours out to 24 hours (`15`-minute steps
  during `working` hours, `5`-minute steps during `warning`)
- Exact phase boundaries (warning start, curfew lock, unlock, release end, and
  day-off midnight)

A full 24-hour timeline fits comfortably around 220–270 entries instead of
archiving about 1,450 per-minute snapshots. `CurfewWidgetSky` renders
`HorizonRenderer.image` at a capped 2x scale (`min(max(displayScale, 1), 2)`)
sized with `HorizonGeometry.fullBleedSkySize(for:)` under
`.contentMarginsDisabled()` so the horizon line falls on the bottom edge of
the widget and the unified countdown and status lockup rests cleanly in the
lower-leading sky. WidgetKit asks for a new timeline after two hours, leaving a
one-hour buffer inside the three-hour minute-exact window.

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
  instead of falling back to the raw schedule and showing "Still up, are we?"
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
expires. A resident pre-upgrade extension can also answer `getAllDescriptors`
under the new bundle version, poisoning `chronod`'s descriptor cache so later
launches of an `AppIntentConfiguration` widget receive `intent = nil` and fail
with `CHSErrorDomain Code=1103`.

`WidgetUpgradeCoordinator` handles both sides:

- Before Sparkle relaunches for an update, `CurfewUpdaterDelegate` implements
  `updaterWillRelaunchApplication(_:)` and stops resident widget extension
  processes for this flavor.
- On launch after a bundle version change, `reconcileAfterLaunchIfNeeded()`
  terminates resident widget extension processes first, registers the embedded
  `CurfewWidget.appex` via `/usr/bin/pluginkit -a` (avoiding
  `LSRegisterURL(appBundleURL, true)`, which drops embedded `.appex` plugins on
  macOS 27.2), requests fresh widget and Control Center reloads for both
  `controlKind` and `moreTimeControlKind`, and saves the reconciled version.
- Process matching checks ExtensionKit's `-LaunchArguments` `serviceName` via
  `KERN_PROCARGS2` first so it still identifies processes after atomic bundle
  replacement unlinks the old binary, then falls back to executable path and
  bundle identifier. Termination sends `SIGTERM`, polls briefly for clean exit,
  and escalates Mach-suspended RunningBoard extensions to `SIGKILL`.
- Reconciliation and pre-update termination events log at `.notice` so macOS
  unified logging persists them by default.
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

## Privacy manifest

`CurfewWidget/Resources/PrivacyInfo.xcprivacy` declares zero tracking, zero
collected data types, `UserDefaults` (`CA92.1` and `1C8F.1`) for shared App
Group reads, and file timestamps (`C617.1`) for snapshot freshness checks.
`CurfewTests/App/PrivacyManifestTests.swift` asserts the manifest ships inside
`CurfewWidget.appex/Contents/Resources/` with those declarations.

## Risk and rollback

The desktop widget reloads only when what it draws changes, and `hours`-mode
idle no longer consumes a reload per idle minute. The live-state JSON gains optional `overrideUntil`, `isCountdownPaused`, and
`palette` fields that older widgets ignore and new widgets default safely when
absent. To roll back, revert the
branch commits.
