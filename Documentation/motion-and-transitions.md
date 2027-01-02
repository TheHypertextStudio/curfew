# Motion and transitions

Curfew uses motion to explain continuity across the day: the countdown easing
toward curfew, the sky deepening into night, the clock gliding into compact
form when a panel opens, and the morning gate advancing cleanly from one prompt
to the next.

## Token table

Every transition on Today, Lockout, Sunrise, and the warning overlays resolves
through `CurfewMotion.animation(_:reduceMotion:)` in
`Curfew/UI/Horizon/CurfewMotion.swift`.

| Token             | Active curve                          | Duration | Purpose                                                      |
| ----------------- | ------------------------------------- | -------- | ------------------------------------------------------------ |
| `clockMorph`      | Spring (response `0.55`, damp `0.86`) | `0.55 s` | Clock repositioning, scale shifts, and `SceneLayout` changes |
| `panelReveal`     | Spring (response `0.42`, damp `0.88`) | `0.42 s` | Evening close-out and override composer entry and exit       |
| `sceneTransition` | Smooth ease                           | `0.45 s` | Lockout to Sunrise, Lockout to Ambient, and wake fade-in     |
| `pageAdvance`     | Spring (response `0.32`, damp `0.90`) | `0.32 s` | Advancing between Sunrise prompt pages                       |
| `microFeedback`   | Snappy ease                           | `0.18 s` | Hover lifts, check toggles, and inline edit reveals          |
| `hushFade`        | Ease in/out                           | `0.40 s` | Interpolating `HorizonHush` behind text as scenes change     |

Under Reduce Motion, every token resolves to a `0.15 s` opacity crossfade with
zero spatial movement or scaling.

## Non-negotiable invariants

1. **Scale clocks with `.scaleEffect`, never animated font sizes.**
   `HorizonClockView` renders at one base font size and connects Lockout,
   Sunrise, and Ambient via `matchedGeometryEffect(id: "rest-clock", in:)`.
   Switching into compact panel mode scales the clock smoothly instead of
   snapping 4x smaller on frame 1.
2. **Animate the parent container, never a `.id(...)`-replaced child.**
   `SunriseGateView` applies `.animation(..., value: pageIndex)` outside the
   page identity boundary so every page advance crossfades and glides cleanly.
3. **Gate every animation through `CurfewMotion`.**
   No raw un-gated `.animation` or `withAnimation` calls live in Horizon
   surfaces, overlays, or AppKit backdrop fades.
4. **Interpolate `HorizonHush` smoothly.**
   `HorizonHush.lerp(from:to:amount:)` ensures brightness, dome radius, and
   `discMask` transition continuously instead of popping off in one frame.
5. **Pause timelines deterministically when settled or asleep.**
   `LockScene.markSettled()` pauses the arrival timeline at `t = 2.0 s`, and
   `RestScreenView` injects `.environment(\.areDisplaysAsleep, !display.isVisible)`
   so `HorizonSkyView` pauses during display sleep.
6. **Verify mid-flight keyframes, not only resting screenshots.**
   `MotionKeyframeSnapshotTests` renders five-frame horizontal filmstrips
   (`t = 0.0, 0.25, 0.5, 0.75, 1.0`) for Lockout arrival and compact panel
   open under `build/screenshots/curfew-motion-*.png`. `CurfewMotionTests`
   verifies Reduce Motion behavior, `HorizonHush.lerp` continuity, and
   deterministic `LockScene` settling.

## Window ↔ Lockout morph

When Curfew's main window is open, visible, unminimized, on the active Space,
and showing `Today`, `RestWindowTransition` in
`Curfew/App/Infrastructure/RestWindowTransition.swift` bridges the covering
`OverlayPanel` and the `Today` window with a GPU-composited `CAShapeLayer`
rounded-rect mask:

- **Lock entry (`animateArrive`)**: expands the covering window mask outward
  from the `Today` window's display-local frame (`cornerRadius: 16`) over
  `0.38 s`, then restores opaque `.black` backing.
- **Unlock (`animateLeave`)**: releases focus and mouse events immediately at
  `t = 0`, flips the departing covering window to non-opaque `.clear`, shrinks
  the mask down to the `Today` window's frame over `min(duration, 0.42) s`,
  crossfades opacity over the final 42%, and orders the window out.
- **Fallback**: when Reduce Motion is enabled, or when no eligible `Today`
  window sits on that display (including `Schedule`, `Journal`, minimized, or
  off-Space windows), `RestWindowStore` runs the standard alpha fade instead.
  Secondary displays always fade independently.

## In-place customization studio

`HorizonCustomizationStudioView` (`Curfew/UI/Customization/`) replaces the
scrolling preview workflow with one live full-bleed Horizon sky hosted directly
over `Today` (triggered via the `Customize` toolbar button,
`Cmd+Shift+E`, or `Customize live` in Settings).

- **Single glass layer**: top bar, bottom dock, and active tray float on the
  sky via `nightPanel`, while option cards inside a tray use flat translucent
  fills instead of nested `.glassEffect()` modifiers.
- **Direct manipulation and continuity**: switching scenes (`Today`, `Warning`,
  `Lock`, `Sunrise`, `Saver`) and dock tabs (`Sky`, `Layout`, `Type`, `Voice`)
  slides selection pills via `matchedGeometryEffect` and morphs the tray
  above the dock via `glassEffectID` and `CurfewMotion.animation(.panelReveal)`.
  Dragging the 24-hour palette-tinted scrubber sweeps the live sky continuously
  across morning, noon, dusk, and night, and every edit records bounded
  undo/redo snapshots (`Cmd+Z`).
- **Resting unlock line**: the lock screen hides `"Unlocks at …"` at rest by
  default (`showsUnlockTimeAtRest == false`), fading it in on hover beside
  `Unlock Mac` (`microFeedback`), showing it in the `OverrideComposer` header,
  and honoring the `Unlock time` toggle with `sceneTransition` animation.
  The line hangs off the controls' edge and takes no room in their row, so
  Unlock Mac never moves under the pointer.

## Horizon audit enforcement

`HorizonMotionAuditTests` guards these invariants across the Horizon, Rest,
Warning, Sunrise, and Customization Studio surfaces:

- **Single `rest-clock` source**: `RestScreenView` suppresses the evening and
  morning clock branches while `isAmbient` is active so `RestAmbientScene` is
  the sole owner of the `rest-clock` matched-geometry identifier.
- **Stable glass container on Sunrise and Customization Studio**:
  `SunriseGateView` keeps `.nightPanel(cornerRadius: 24)` outside
  `.id(pageIndex)`, and `HorizonCustomizationStudioView` keeps one
  `.nightPanel(..., glassID: "studio-tray", ...)` outside `.id(activeTray)`.
- **Overlay exclusivity and safe insets**: `CustomizationStudioState` closes
  the clock style popover when switching trays or opening inline headline
  editing, `TodayView.canvasSafeInsets` reserves space for top health banners
  and bottom Sunrise notices, `HorizonCustomizationStudioView.safeInsets`
  expands bottom clearance to `340 pt` when the Voice custom line editors open,
  and `LockoutScreenView.sceneFrames(..., includesLeaveButtonRoom: true)`
  reserves room for the evening leave button.
- **Full-range `CurfewMotion` gating**: `WarningNoticeView`,
  `ImmersiveWarningOverlayView`, `HoldToConfirmButton`, `ReflectionFormView`,
  `HorizonTimeScrubber`, and studio controls route all animations and
  `matchedGeometryEffect` / `glassEffectID` transitions through `CurfewMotion`
  and `accessibilityReduceMotion`. `WarningNoticeView` also bypasses its
  1-second `TimelineView` when displaying a fixed preview timestamp.

## Workspace, setup, settings, and menu bar audit

`WorkspaceMotionAuditTests` guards the non-Horizon surfaces:

- **Reduce Motion gating**: `MainWindowView`, `ScheduleView`, `DayRuleRow`,
  `JournalPage`, `JournalView`, `JournalYearReviewView`, `JournalStopChart`,
  `JournalYearGridView`, `ReflectionPromptsView`, `GettingStartedScaffold`,
  `GettingStartedView`, `GettingStartedStyle`, `SetupOpeningView`,
  `SetupAccountView`, `SetupScreens`, `SetupScheduleWeek`,
  `ActionFeedbackButton`, `MenuOneThingRow`, `CurfewMenuBarLabel`,
  `MenuStatusCard`, `EnforcementHealthBanner`, `CameraLiveIndicator`,
  `WorkBlockBlockedView`, `SettingsView`, `RestScreenSettingsView`,
  `RestAppearancePreview`, `RestAppearanceRows`,
  `RestScreenSaverSetupSection`, `SunriseSettingsView`,
  `SettingsPresencePanel`, `SettingsDevicesPanel`, `SettingsWorkBlocksPanel`,
  `CommitmentSettingsPanel`, and `LicenseView` route animations,
  `matchedGeometryEffect`, and `.symbolEffect(.pulse/.wiggle)` through
  `CurfewMotion` and `accessibilityReduceMotion`.
- **Stable transition containers**: `GettingStartedScaffold` wraps its
  `.id(...)`-keyed headline, content, and footer swaps inside `ZStack`
  containers so outgoing and incoming steps never double-stack or widen rows.
  `JournalYearReviewView` drops `.id(style)` beside `.keyframeAnimator` and
  connects resting and customizing stages with `matchedGeometryEffect`.
- **Duplicate control removal and drift fixes**: `JournalPage` omits the
  redundant empty-state `"Edit prompts"` button because `JournalView`'s toolbar
  always provides it. `SettingsPresencePanel` omits the duplicate `"Turn off"`
  action row stacked above the camera consent toggle. `RestOwnWordsRow` syncs
  external `customLines` updates, `GettingStartedView.load()` reads
  `model.opensAtLogin`, `RestScreenSaverSetupSection` refreshes
  `usesSelectedSaver`, and `MenuStatusCard` routes `"Presence settings"` to
  `.presence` while dismissing the menu on health-warning actions.
- **Clamped tooltips and shared timelines**: `JournalStopChart` and
  `JournalYearGridView` hide unmeasured tooltips and clamp `tipY` to `>= 0`.
  `SettingsDevicesPanel` refreshes relative timestamps on a 60-second
  `TimelineView`, and `SettingsWorkBlocksPanel` shares one 15-second
  `TimelineView` across its running-block and Chrome rows.

See [Liquid Glass and optical layout](liquid-glass-and-optical-layout.md) for
optical glyph measurement, concentric radii, and glass layer rules.
