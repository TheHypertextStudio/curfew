# Full-screen lockout coverage and immersive warnings

Maintainers implementing or reviewing macOS overlay, focus, input-blocking, and warning changes should use this specification to keep full-screen apps from bypassing Curfew without breaking assistive tools or burning CPU. Read [the execution plan](internal/fullscreen-lockout-and-warnings-plan.md) to pick up the remaining work packages.

## Why full-screen bypassed Curfew

Curfew previously built warning tint and lockout windows from plain `NSWindow` instances inside a `.regular` application, checked `window.isVisible` as a proxy for coverage, activated once via `NSApp.activate(ignoringOtherApps: true)`, and observed neither Space switches nor `IsSecureEventInputEnabled()`. macOS WindowServer refused to place those windows into another app's native full-screen Space, `isVisible` stayed `true` on hidden Spaces, and `Ctrl+Arrow` also swallowed `Ctrl+Option+Arrow` VoiceOver navigation.

## WindowServer host and assistive coexistence

All warning, morning daybreak, and lockout overlays use `OverlayPanel`, a borderless `.nonactivatingPanel` subclass of `NSPanel` configured with `[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`, `isFloatingPanel = true`, and a passthrough `constrainFrameRect(_:to:)` override so AppKit does not clamp overlays below the menu bar or display notch. Lockout and daybreak panels sit at `CGWindowLevelForKey(.screenSaverWindow) + 1` (level 1001) so they cover borderless presentation players such as Keynote or VLC while staying below `CGShieldingWindowLevel()`, which keeps VoiceOver captions, Accessibility Keyboard, Zoom, Switch Control, SecurityAgent, and Touch ID prompts unobstructed.

Curfew retains its `.regular` activation policy instead of toggling between `.regular` and `.accessory` at runtime. Toggling activation policy hides and shows the Dock icon, which confuses users and third-party window managers such as AltTab, Aerospace, and yabai; instead, Pass 2 will order out Curfew's ordinary windows during lockout so activation stays in place.

`LockoutShortcutPolicy` now leaves `Ctrl+Option+Arrow` untouched for VoiceOver while blocking `Ctrl+Arrow`, `Ctrl+Cmd+F`, and `Fn+F`. Users can also configure `FullScreenLockoutMode` locally in `CurfewSettings` (defaulting to `coverAndRecover` without changing sync schemas) to choose between automatic recovery (`coverAndRecover`), overlay-only coverage (`coverOnly`), or immediate graceful exit (`exitFullScreen`).

We rejected moving the lockout window into a separate `LSUIElement` XPC helper app because splitting the close-out editor and override composer across IPC adds state drift risk. We would revisit a separate helper process only if real-Mac acceptance on macOS 27 shows WindowServer blocking `.regular`-owned `NSPanel` instances from covering native full-screen Spaces even after ordinary windows are ordered out.

## Light-to-immersive warning cadence

System notifications stay light and gentle early while visual and audio cues escalate for users in full-screen apps or Focus modes:

| Stage | System notification | On-screen cue | Audio |
| --- | --- | --- | --- |
| `T-30`, `T-15` | `.active` banner (with `willPresent` enabled) | Dismissible corner glass notice on all Spaces plus 2 s top-edge shimmer | None |
| `T-5` | `.timeSensitive` banner | Non-dismissible corner notice with inline extension control plus static Horizon dusk perimeter vignette | Subtle dusk chime if notifications are suppressed |
| `T-2`, `T-1` | `.timeSensitive` banner | Deeper perimeter vignette (solid border under Reduce Transparency) | Subtle dusk chime if notifications are suppressed |
| Final 60 s / 10 s | None | Seconds countdown emphasis plus layer-opacity edge pulse in final 10 s (static under Reduce Motion) | Subtle chime at `T-10s` if suppressed |

## Coverage verification and performance budget

`LockoutCoverageEvaluator` inspects awake displays through a two-tier pipeline documented in [the coverage flow diagram](fullscreen-coverage-flow.mmd). Zero `CGWindowListCopyWindowInfo` calls run when Curfew is unlocked, when displays sleep, during the screensaver handoff, or during steady idle ticks when fast AppKit checks (`isOnActiveSpace`, `occlusionState`, and frontmost PID) pass.

On lockout entry, debounced Space switches (150 ms), non-Curfew app activations, occlusion drops, screen changes, or at most once every 10 seconds while user input is active (`secondsSinceLastInput < 5.0`), Curfew checks windows above each panel and ignores system or assistive owners (`WindowServer`, `Dock`, `ControlCenter`, `NotificationCenter`, `ScreenSaverEngine`, `SecurityAgent`, `CoreServicesUIAgent`, `VoiceOver`, `UniversalAccessAuthWarn`) as well as small HUDs covering less than 35% of display area (Zoom PiP, Raycast, 1Password Quick Access, CleanShot X).

When an awake display stays uncovered under `coverAndRecover`, recovery advances through four bounded stages: in-place cover at `0 ms` (Stage 0), off-Space panel re-attachment at `400 ms` (Stage 1), off-main-thread `AXFullScreen = false` with a `0.25 s` messaging timeout or `NSRunningApplication.hide()` with a `10 s` per-PID cooldown at `1.5 s` (Stage 2), and `ScreenSaverEngine` backstop at `5.0 s` (Stage 3). Non-Curfew key and click input is dropped only during active Stage 1–3 recovery so a visible app never appears frozen for more than a fraction of a second.

## Health, auditability, and open gaps

Pass 2 still needs to wire live `CGWindowListCopyWindowInfo` occlusion reads, `IsSecureEventInputEnabled()` health polling, Stage 2–3 system adapters, and the immersive warning views and notification upgrades. `curfew-daemon` stays isolated from transient window-occlusion state so Space animations never trigger root shutdowns. Hardware verification on a signed build across native full-screen, Split View, multi-monitor separate Spaces, Secure Keyboard Entry, and VoiceOver remains open until Pass 2 lands.

Rollback removes `OverlayPanel`, `LockoutCoveragePolicy`, and `fullScreenLockoutMode` while leaving persisted settings readable because `CurfewSettings` decodes the field with `decodeIfPresent` defaulting to `.coverAndRecover`.
