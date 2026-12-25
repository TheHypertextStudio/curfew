# Full-screen lockout coverage and immersive warnings

Maintainers implementing or reviewing macOS overlay, focus, input-blocking, and warning changes should use this specification to keep full-screen apps from bypassing Curfew without breaking assistive tools or burning CPU. Read [the execution plan](internal/fullscreen-lockout-and-warnings-plan.md) to pick up the remaining work packages.

## Why full-screen bypassed Curfew

Curfew previously built warning tint and lockout windows from plain `NSWindow` instances inside a `.regular` application, checked `window.isVisible` as a proxy for coverage, activated once via `NSApp.activate(ignoringOtherApps: true)`, and observed neither Space switches nor `IsSecureEventInputEnabled()`. macOS WindowServer refused to place those windows into another app's native full-screen Space, `isVisible` stayed `true` on hidden Spaces, and `Ctrl+Arrow` also swallowed `Ctrl+Option+Arrow` VoiceOver navigation.

## WindowServer host and assistive coexistence

All warning, morning daybreak, and lockout overlays use `OverlayPanel`, a borderless `.nonactivatingPanel` subclass of `NSPanel` configured with `[.fullScreenAuxiliary, .stationary, .ignoresCycle]`, `isFloatingPanel = true`, and a passthrough `constrainFrameRect(_:to:)` override so AppKit does not clamp overlays below the menu bar or display notch. Lockout and daybreak panels sit at `CGWindowLevelForKey(.screenSaverWindow) + 1` (level 1001) so they cover borderless presentation players such as Keynote or VLC while staying below `CGShieldingWindowLevel()`, which keeps VoiceOver captions, Accessibility Keyboard, Zoom, Switch Control, SecurityAgent, and Touch ID prompts unobstructed.

Curfew retains its `.regular` activation policy instead of toggling between `.regular` and `.accessory` at runtime. Toggling activation policy hides and shows the Dock icon, which confuses users and third-party window managers such as AltTab, Aerospace, and yabai. When lockout engages, `LockoutFocusController` orders out Curfew's visible ordinary windows (`hideOrdinaryWindows`) before activating Curfew with `NSApp.activate()`, and restores them on unlock so activation does not switch Spaces when `AppleSpacesSwitchOnActivate` is on.

`LockoutShortcutPolicy` now leaves `Ctrl+Option+Arrow` untouched for VoiceOver while blocking `Ctrl+Arrow`, `Ctrl+Cmd+F`, `Fn+F`, and the trackpad gesture stream the Dock consumes (`LockoutGesturePolicy`, raw event types 29, 30 and 31; see [One window per Space](#one-window-per-space)) without tapping pointer motion. Users can also configure `FullScreenLockoutMode` locally in Settings → Limits (`SettingsFullScreenLockoutPanel`) to choose between automatic recovery (`coverAndRecover`, the default), overlay-only coverage (`coverOnly`), or immediate graceful exit (`exitFullScreen`).

We rejected moving the lockout window into a separate `LSUIElement` XPC helper app because splitting the close-out editor and override composer across IPC adds state drift risk. We would revisit a separate helper process only if real-Mac acceptance on macOS 27 shows WindowServer blocking `.regular`-owned `NSPanel` instances from covering native full-screen Spaces even after ordinary windows are ordered out.

## One window per Space

None of these overlays joins every Space. macOS hides a window that joins every Space for the whole Space slide and returns it about 0.6 s after the slide lands, which uncovered the desktop under the lock during a three-finger swipe. Instead, the warning dim, the warning notice, the lock and the morning screen each keep one window per display on every Space the person visits (`SpaceWindows`, `RestWindowStore`). A window that belongs to a Space slides in with it. AppKit can only place a window on the Space the person is on, so each Space gets its window when the person first arrives there. `NSWorkspace.activeSpaceDidChangeNotification` adds it as soon as the slide lands, and the per-tick reconcile adds it if that notification is missed. The first visit to a Space during a lock therefore still shows that Space for about one second. Every later visit is covered for the whole slide. `LockoutCoverageMonitor` reads each display's window on the active Space, so a Space without one still reads as uncovered and goes through recovery.

That first-visit gap is why the lock does not rely on per-Space windows alone. While the lock is up, `LockoutKeyInterceptor` stops the Space switch from starting. Its session event tap swallows Control-arrow and Control-1 through Control-0, plus the whole trackpad gesture stream the Dock consumes: raw event types 29 (generic gesture), 30 (Dock control) and 31 (the fluid touch gesture macOS 27 adds). That stream carries the three- and four-finger Space swipe, Mission Control, App Exposé and the spread to Show Desktop. CGEventType declares none of these values, so an OS update can move them. The per-Space windows cover only the switches the tap cannot see, such as another app activating on another Space. The tap needs Accessibility trust, and demo and capture runs skip it unless staging acceptance opts in. That is why a demo recording can still show a Space switch.

## Light-to-immersive warning cadence

System notifications stay light and gentle early while visual and audio cues escalate for users in full-screen apps or Focus modes:

| Stage          | System notification                           | On-screen cue                                                                                                                                                                                                         | Audio                                                                     |
| -------------- | --------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| `T-30`, `T-15` | `.active` banner (with `willPresent` enabled) | Dismissible corner notice with "15 more minutes" and "Call it a day", leaving after 20 s unless the pointer or keyboard is in it, plus a 2 s neutral top-edge shimmer on stage entry (none under Reduce Motion)       | None                                                                      |
| `T-5`, `T-2`   | `.timeSensitive` banner                       | Notice that stays until the lock, plus the continuous dusk dim: an elliptical neutral black vignette, darker at the edges, that deepens every second (a flat dim with a warm-white outline under Reduce Transparency) | Subtle dusk chime if notifications are suppressed and enabled in Settings |
| `T-1`          | `.timeSensitive` banner                       | Notice with no actions and a seconds countdown, the deepest dusk, and the final-minute perimeter border (high-contrast under Reduce Transparency)                                                                     | Subtle dusk chime if notifications are suppressed and enabled in Settings |
| Final 10 s     | None                                          | Border opacity breath (static under Reduce Motion); the notice fades out as the countdown reaches zero                                                                                                                | Subtle chime at `T-10s` if suppressed and enabled in Settings             |

The notice counts whole minutes ("30 min left") and shows seconds only in the final minute. Its panel deepens from the palette's dusk to the lock's night as the dim deepens. Clicking it opens Curfew. It sits a fixed distance below the menu bar or notch measured from the whole screen (`WarningNoticeCoordinator.noticeFrame`), so it does not move when the person enters a full-screen Space that has no menu bar. One view, `ImmersiveWarningOverlayView`, draws the dusk dim, the shimmer and the border. The dim reads `WarningDusk.progress` once a second, so nothing steps at a warning stage. A window made later for a newly visited Space joins without replaying the shimmer.

## Coverage verification and recovery

While a lock is enforced, `LockoutCoverageMonitor` checks that the lock panels are what the person sees. [The coverage flow diagram](fullscreen-coverage-flow.mmd) shows the same steps.

The monitor runs a cheap check on every tick and reads the window list only when it has to. The cheap check passes when Curfew is the frontmost app and every awake panel is on the active Space and visible. It reads the window list in three cases:

- The cheap check fails.
- A Space, app, window, or display changed. The read waits 150 ms so that a Space animation can finish.
- The last read is 2 seconds old while someone is using the Mac, or 10 seconds old while nobody is. This catches an app that draws above the panel without changing Space.

Nothing runs when Curfew is unlocked or when every display is asleep. The monitor also stands down while the password screen, another user's session, or the screen saver owns the displays, because recovery would fight the password prompt.

A display is uncovered when its panel is on another Space, or when another app's window above the panel covers at least 35% of the display. Windows that belong to the system or to assistive tools, such as VoiceOver and the password prompt, never count. Smaller panels such as a picture-in-picture video do not count either.

Recovery rechecks every 0.5 seconds until the display is covered, and it adds steps as time passes:

| Uncovered for | Step                                                                                                                                                                                                |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 0.4 s         | Order the panel out and in again so that macOS attaches it to the active Space.                                                                                                                     |
| 1.5 s         | Ask the app in the way to leave full screen through Accessibility, or hide it. Curfew repeats this for one app at most every 10 seconds.                                                            |
| 5 s           | Put the displays to sleep, at most every 15 seconds. This step needs a panel that is on another Space or fully hidden. A screen-dimming tool that leaves the lock partly visible never triggers it. |

`FullScreenLockoutMode` changes the steps. `coverOnly` stops after the first one, and `exitFullScreen` runs the second one immediately. Curfew never quits the other app, so unsaved work stays open.

An earlier design started `ScreenSaverEngine` as the last step and dropped keyboard and mouse input during recovery. Display sleep replaces the saver because a saver can fail to start and can be dismissed into the same uncovered Space. Dropping input was removed because a fault in the check would have left a Mac that accepts no input.

## Display sleep during a lock

The lock hides its content when a display sleep begins and shows it on the display-wake notice. macOS sends no wake notice when a sleep is cancelled. `OverlayCoordinator` therefore shows the lock again when it has been hidden for 5 seconds while a display is lit.

## Health, auditability, and open gaps

Each change in coverage writes a `lockout.coverage_changed` line to the [audit log](audit-log.md), which includes the app that was in the way. While lockout is enforced, `CurfewAppModel` also polls `IsSecureEventInputEnabled()` via `SecureInputProbing`, surfaces `.degradedSecureInput` in `EnforcementHealth` when another app holds Secure Keyboard Entry, and logs `lockout.secure_input_detected` once per rising edge without offering a spurious Accessibility prompt. `curfew-daemon` does not read coverage, so a Space animation can never cause a shutdown.

`FullScreenLockoutTests` puts TextEdit in full screen on the isolated CI Mac and checks that the real lock covers it. The continuous dusk dim with its shimmer and final border, the per-Space notice and its actions, the notice's full-screen geometry, the local-only fallback chime toggle, and the Dock gesture stream blocking are covered in the unit suite and headless snapshot captures. Split View, several displays with separate Spaces, Secure Keyboard Entry, Focus/DND banners, and VoiceOver navigation still require verification on a signed build, alongside adding the production time-sensitive notification entitlement.

`scripts/signed-lockout/run.sh` runs the real lock from a signed Debug build on a Mac with a display. `prepare` makes a marked build, and `lock` shows five short locks: over the desktop, over a full-screen app, over an app that enters full screen during the lock, over an app in presentation mode, and during Secure Keyboard Entry. It checks every connected display and writes a screenshot and result for each case. The marked build keeps temporary settings, registers no background helper and cannot shut the Mac down. The lock is only that process's windows, so ending the process gives the Mac back, and a separate timer ends each one within 60 seconds. The check does not cover Split View, separate Spaces switched off, Focus banners, trackpad swipes or VoiceOver, which still need a person.

Rollback removes `OverlayPanel`, `LockoutCoverageMonitor`, `LockoutCoveragePolicy`, and `fullScreenLockoutMode` while leaving persisted settings readable because `CurfewSettings` decodes the field with `decodeIfPresent` defaulting to `.coverAndRecover`.
