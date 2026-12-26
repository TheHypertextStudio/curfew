# UI review and collateral

## Release collateral

`collateral/matrix.json` lists every release still and story, and the shared
`hypertext collateral` command from `TheHypertextStudio/product-standards` is
the only thing that captures them:

```sh
just collateral 0.1.0                       # capture and verify the whole set
just collateral 0.1.0 --moment today        # one still again
just collateral 0.1.0 --story first-setup   # one story again
```

It builds an unsigned Debug app, launches the demo fixture once per image and
records only that window, so nothing on the Mac is brought forward or changed.
It needs Screen Recording permission. The set lands in `~/Collateral/curfew`,
outside the repository. Look at every image at full size before using it.

To add a screen, add a moment to the matrix. `env` picks the surface with the
same switches a launch by hand uses, listed below, and `clock` sets the date and
time it shows when that is not 9:41 AM on the matrix's day. No Swift change is
needed unless the fixture lacks the state.

`CurfewCollateralHost` in `Curfew/App/Demo/` is the app's side. During a
capture:

- The demo's clock is the matrix's clock. The Journal ends the day before, that
  morning's one thing is answered, and nothing later has happened yet.
- Today, the warning and the menu speak as though Curfew is on, because that is
  what a person sees. Enforcement itself stays off, as in every demo.
- The lock, the close-out, the override and Sunrise are the real scene in one
  1440 by 900 window, and the warning is its real panel at an ordinary window
  level. The stage's covering windows are never opened.
- Setup opens on the screen `CURFEW_DEMO_SETUP_STEP` names, such as `schedule`
  or `ready`, and waits for its sky to settle.
- A capture works while another app is full screen, and its window comes back to
  the front when something covers it. macOS stops animating a window nobody can
  see, so the recording would freeze.
- macOS adds nothing of its own to the picture. It covers the close, minimize
  and zoom buttons of a window being recorded with a purple sharing badge, so a
  story hides them; a still keeps them. The Writing Tools button is off.
- Windows open on the display with the most pixels per point, so a Mac with an
  ordinary external monitor still records at Retina scale on its own screen.

The menu bar menu is not in the set: it is not a window the capture command can
record.

## State review

`just review-states` opens every demo state in the real app and checks its
words, its controls and that its window fits. XCUITest controls the desktop, so
run it on a spare Mac with a display of at least 1280 by 900. It runs from the
`CurfewStateReview` test plan, which the `CurfewUITests` acceptance plan skips,
and keeps no images. A demo-fixture launch never starts Sparkle, so the
first-launch "Check for updates automatically?" window cannot cover a fixture.

Run one family with `-only-testing`, for example
`CurfewUITests/StateReviewTests/testDistinctSettingsStates`. Native stepper
values may be numeric rather than strings, so zero-budget assertions compare
their numeric value and report the original value on failure.

## Isolated launches

Keep the shell command running while inspecting the app (do not background it in
an ephemeral shell). For example:

```sh
CURFEW_DEMO_FIXTURE=1 CURFEW_DEMO_SCENARIO=settings \
CURFEW_DEMO_STATE=assistant-on CURFEW_DEMO_APPEARANCE=dark \
CURFEW_DEMO_SIZE=minimum \
build/Build/Products/Debug/Curfew.app/Contents/MacOS/Curfew \
-SUEnableAutomaticChecks NO -SUHasLaunchedBefore YES
```

These flags exist only in Debug. Demo models cannot arm enforcement and use
throwaway settings, history, deadlines, license preferences, helper registration,
and daemon RPC. They do not start sync, assistant sockets, shared request queues,
or widget writes. Assistant registration and uninstall confirmation do not change
real configuration or delete real data in demo mode. Copy Configuration explicitly
writes the clipboard and shows “Copied.” Do not activate a real license or follow
purchase links during visual review.

`DemoScenario` selects the surface. `DemoReviewState` enumerates permission,
helper, consent, license, sync, schedule, journal, and override variants. A synthetic
“ready” helper is visual proof only; it does not prove signed XPC connectivity.
`CURFEW_DEMO_SETTINGS_SECTION` accepts the stable Settings raw identifiers.

Settings uses 860×620 content at default and 760×520 at minimum. The main workspace
uses 1080×720 and 980×660. Setup uses 920×660 and 820×600. Full-screen
overlays match the display and do not have a separate minimum window size.

## Playing first-run setup

The unsigned Debug fixture can walk through setup by itself, so the whole first
run can be recorded without a pointer and without taking the keyboard away.
Both switches are Debug-only and need the demo fixture; a signed build ignores
them.

```bash
open -g -n "build/Build/Products/Debug/Curfew Dev.app" \
  --env CURFEW_DEMO_FIXTURE=1 --env CURFEW_DEMO_SCENARIO=getting-started \
  --env CURFEW_DEMO_SETUP_WALKTHROUGH=1 --env CURFEW_DEMO_STAY_BEHIND=1
```

`CURFEW_DEMO_SETUP_WALKTHROUGH=1` plays the opening and then presses through
every screen on a timer (about 50 seconds), moving two nights on the way.
`CURFEW_DEMO_STAY_BEHIND=1` stops the fixture bringing itself forward. The
`first-setup` story records the same walkthrough, starting it when the recorder
is ready and marking each screen as it settles.
The fixture trusts Accessibility already, so the recording shows "Allowed"
without the System Settings drag.
It allows notifications on the warnings screen and installs the helper on the
next one, so the last screen shows finished setup with no warning about a missing helper.

## Acceptance

Review actual images for clipped or missing controls, text density, contrast,
alignment, scrolling, and dominant actions. Share labeled before/after images
inline with the user. The full inventory is in `ui-state-review.md`; record gaps
rather than treating fixture availability as acceptance.

Exercise keyboard traversal and VoiceOver separately. Verify Reduce Motion and
Reduce Transparency on the real UI. Real grants/revocation, signed helper
registration/approval/connectivity, shutdown, authentic license activation,
assistant restart/config replacement, export filesystem errors, and uninstall
partial failure require independent system verification. No production release
is part of this change.

The first Settings treatment was rejected during visual review. The revision uses
neutral system surfaces, a compact sidebar, grouped General options, and disclosed
connection details. Capture the revised General at both sizes with missing
Accessibility access, not just the healthy fixture. No all-caps overlines or
letterspaced captions are permitted; check Journal date headings and calendar
labels as well as Settings. These presentation changes do not migrate stored data
or change approval or enforcement rules; rollback is confined to the UI views.

Shared primary, secondary, and link buttons now dim when disabled. Their press
feedback respects Reduce Motion. Verify empty-key Activate and gated setup Next
buttons visually, as well as their accessibility enabled state. This changes
presentation only; activation and setup gates are unchanged.

Lower-position captures must target the content pane rather than the navigation
sidebar. The capture harness verifies the vertical scroll value reaches the end;
when no bar exists, lower text and controls must fit within the pane. A failed
assertion invalidates the capture rather than silently producing a duplicate.

Native NSAlert confirmations are AX dialogs, not standard windows. Assert their
buttons and capture the dialog itself. Native Form disclosure rows require the
chevron hit target; verify the expanded accessibility value before capturing
technical details. Clicking the row center alone is not sufficient proof.

Capture the small warning countdown window itself, not XCUIScreen: the warning
layer is translucent and a full-screen capture includes unrelated desktop content.
The older full-screen warning images failed visual acceptance and are excluded
from the review gallery. Full-screen lockout captures target the asserted overlay.

`just snapshot` also writes the bare Horizon scene at four moments of a 7 AM to
6 PM day: `curfew-horizon-afternoon.png` (3:30 PM), `curfew-horizon-last-light.png`
(12 minutes before curfew), `curfew-horizon-locked.png` (9:41 PM) and
`curfew-horizon-morning.png` (4 minutes after unlock). Compare them with
`Documentation/design/horizon-prototype.html`. The headless harness draws every
sky with the CPU reference renderer (`HorizonRenderer` in `CurfewAtmosphere`)
through the `horizonSkyRendering` environment value, because its rasterisers do
not run the on-screen Metal shader; `HorizonSnapshotTests/testShaderRenderingInHeadlessHarness`
prints whether each path draws the shader. The live app and the screen saver use
the shader, so check them on screen as well.

Color review must compare Settings, Today, Schedule, and Journal together in both
appearances. Settings and workspace use shared canvas/sidebar roles; sky scenes
use shared control colors. A global palette change invalidates prior appearance
captures, so regenerate the matrix instead of mixing revisions in one gallery.

## Background-only work

When the user prohibits screen takeover, do not run UI tests, launch demo windows,
activate apps, manipulate macOS appearance/accessibility preferences, or capture
new screenshots. Builds and lint/format checks stay in the background. The normal
Xcode unit target uses Curfew as its app host, so use the hostless theme subset
when a strict no-window guarantee is required:

```sh
scripts/test-theme-background.sh
```

This generates `build/theme-background/`, symlinks the real source files, and runs
Swift Testing without `CurfewApp` or a GUI app host. Tests resolve symlink paths
when reading the repository's asset and presentation sources. The package uses
local CurfewKit sources and does not fetch external packages or write user data.
Record that this is a targeted subset and defer the full hosted suite. Do not
mix earlier screenshots into final-theme acceptance; recapture only when the
user authorizes foreground verification again.

## Background-only integration review

The user has stopped local screen-affecting verification. Do not run
`just collateral`, `just review-states`, UI tests, app-hosted unit tests or fixture app
launches on this Mac. Background format/lint, hostless packages, and `xcodebuild build` /
`build-for-testing` are permitted. Do not change permissions or register helpers.

Remote GitHub macOS runners are authorized for full hosted unit tests, interactive
UI checks and the screenshot matrix. Review the artifacts from the exact PR head,
assert account/Connections as well as the intended fixture state, and share labeled
images inline. Preserve the complete capture set outside this disposable worktree
before cleanup. Earlier captures are historical baseline evidence, not proof of
this integrated build. Keyboard/VoiceOver/Reduce Motion/Reduce Transparency and
signed helper flows need explicit evidence; list remaining gaps honestly.

Authenticated liveness integration: after authenticated arming or a matching heartbeat, legacy heartbeat files cannot keep that window alive. Unmigrated legacy windows retain file fallback. `AuthenticatedDaemonControlTests` covers persistence and binding to the current window; signed transport verification remains a remote/system acceptance gate.

Remote CI follow-up: screenshot extraction preserves the original failed UI-test exit status before attempting export. Authenticated liveness accepts a still-active local source during delayed stronger remote-deadline delivery, without changing effective authority or accepting unknown IDs. Regression checks cover both cases.

Fixture safety review: demo Settings uses an ephemeral account secret store and inert enrollment services; synthetic camera authorization cannot prompt TCC or open Camera Settings. Real account checkpoints, recovery keys, network enrollment, and camera access stay outside captures. ThemeConsistencyTests includes a fixture-wiring regression (14 theme/UI-source tests total). Assistant disclosure includes activity access.

Remote full-suite follow-up: package endpoints now derive app/widget service isolation from their bundle identity when app-only compilation flags cannot propagate into SwiftPM; standalone tools retain their explicit service flag. Setup tests inject Accessibility trust, consent-copy expectations use the approved shorter labels, and the browser uninstall test waits for actual enqueue under loaded CI.

Remote capture correction: fully fitting native forms may expose a scrollbar with zero range. Bottom captures now verify the lowest text/control bounds as well as scrollbar position, and accommodate native wheel direction; long clipped panes still fail. The initial remote General capture was visually inspected and shared inline; it is interim evidence until final-head recapture.

The independent `landing/` package owns Astro source and native Workers hosting. Root commands and `just landing` use that package directly; backend workspace setup does not publish the frontend.

Visual inspection found the isolated runner Dock overlapping Today’s primary action. Screenshot CI now hides and delays only its own Dock before capture; no local desktop preferences change. A workflow regression check protects this capture setup, and unobstructed recaptures are required.

Full-resolution Today review found washed-out schedule labels over the bright sky/page fade. The hero now uses the shared atmospheric text scrim and supporting-text role, backed by the same contrast-tested surface as reflection/override inputs. `todayHeroPalette` was observed failing first; the existing white-backdrop checks establish at least 4.5:1 for both text roles. Recapture Today in both appearances and window sizes.

The shared sky text scrim also protects lockout status and recovery controls. Faint per-view text-opacity variants were replaced with the shared supporting-text role, including shutdown failure, cooldown, validation, and exhausted-budget messages. `lockoutAtmosphericPalette` was observed failing before implementation. This changes presentation only, with no enforcement or exception-policy change.

For state-consistency review, compare scheduled lock periods with protection off,
unfinished setup with Accessibility already granted, completed setup after revoked
permission, and pending assistant requests whose action is no longer available.
Consent captures must show the concrete requested change and delay, not only its
tool name. Browser connection diagnostics are now under Connection details; a
checked Limit Chrome preference alone does not establish current enforcement.

The capture Mac must have a display large enough for the default workspace: a
non-scaled mode of at least 1280×900. The shared Studio pipeline does not run
captures yet, so run them on a spare Mac and never change the user's display
mode to make room. Each window capture compares screenshot and AX window sizes;
a clipped right/bottom edge is a failure. Prior 1024px default workspace images
remain historical evidence only and cannot establish complete layout acceptance.

Account consistency captures add `account-offline`, `account-sign-in-required`, and `account-helper-unavailable` in both appearances and sizes. They use an explicitly injected no-op account transport; the helper rejection is synthetic. Assertions require the matching status and repair action before window capture. No account sign-in, Keychain, network enrollment, or helper registration occurs.

Additional account cases `account-update-failed` and `account-helper-hidden` verify that local failures do not claim removed access, and unavailable features do not direct users to hidden controls. Both appearances and window sizes are captured remotely.

Menu bar checks use `testMenuBar` on a spare Mac. They click the
accessible native status item (`curfew-status-item`), require the hosted status
card `curfew-menu-status` and the native menu items “Open Curfew” and
“Settings…”, and check the card's 336-point width (`MenuStatusCard.menuWidth`).
The status item's accessibility value is the same live status shown in the card.
Never substitute a desktop capture or a separately hosted copy of the view. The shared scrim change is
presentation-only and can be reverted without changing stored settings or services.

An explicit off-plus-warning fixture keeps the scheduled extension flag true while
Curfew remains disarmed. Both remote interaction and capture assertions require
the menu to say “Curfew is off.”, offer “Turn on Curfew” and offer no “15 more
minutes,” preventing an
inapplicable menu action from consuming the weekly budget.

Remote capture regression: locked evaluations retain a zero-minute display value.
Today now checks the phase explicitly before showing a countdown, so an off Mac
with a past scheduled lock shows “Curfew is off. Review your schedule.” instead
of “0:00.” The state-consistency capture runs first to expose fixture failures
early. `PresentationStateTests.lockedCountdown` and the remote capture both cover
this presentation-only correction; enforcement and stored schedules are unchanged.

Returning setup review now derives its content from the saved setup state instead
of the walkthrough cursor. A revoked Accessibility grant immediately shows its
repair action; completed review hides the first-run checklist and never arms
protection. The remote missing-permission capture exposed a real blank-panel
regression. `PresentationStateTests.setupReviewContent` and the setup-review
capture states cover the correction. CI runs the new state matrix in a separate
preflight before the full capture sweep, preserving failure diagnostics early.
No permission, persistence, enforcement, or onboarding completion rules changed.
Rollback is limited to presentation and CI ordering.

The setup window chooses its first screen as it appears, before the demo
scenario is applied. A capture state that changes that choice must be set when
the demo model is built, as the setup-review states are.

The preflight uses ten independent XCTest methods, one per state family. A failure
in one state does not prevent the other families from being exercised; each still
asserts its own screen and state before attaching an image.

The state preflight includes `testConsistencyExhaustedRequest`:
`assistant-exhausted` must show the actual pending consent sheet, an exhausted
weekly allowance, disabled Approve, and enabled Deny. Run it only on the isolated
runner under the current no-local-UI restriction. The four captures use both
appearances and both supported window sizes; screenshots alone do not prove the
core grant guard. `AuditGrantWiringTests.exhaustedAIExtensionIsNotGranted` covers
manual and automatic approval through the actual app model on the remote runner.
