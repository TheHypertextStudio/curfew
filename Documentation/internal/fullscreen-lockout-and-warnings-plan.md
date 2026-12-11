# Full-Screen Lockout and Immersive Warnings — Parallel Execution Plan

This plan covers every remaining engineering, integration, and release task for full-screen lockout coverage and pre-lockout warnings. It splits the code work into four file-disjoint Wave 1 tracks so smaller, faster agents (for example Gemini Hydrogen) can execute in parallel without merge conflicts, followed by one Wave 2 integration pass and Wave 3 release/hardware gates.

**Specification:** [Full-screen lockout coverage and immersive warnings](../fullscreen-lockout-and-warnings.md) and [coverage flow diagram](../fullscreen-coverage-flow.mmd).

---

## 1. Baseline Already Complete or In Flight

Workers must build on top of this baseline instead of duplicating it:

| Work                                   | Status           | Summary                                                                                                                                                                                                                                                                                                                                                                                             |
| -------------------------------------- | ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Pass 1 + PR #175                       | Merged on `main` | `OverlayPanel`, `FullScreenLockoutMode`, `LockoutCoverageEvaluator`, `LockoutCoverageMonitor`, `FullScreenLockoutTests`, `pmset displaysleepnow` recovery, and `LockoutShortcutPolicy` (`Ctrl+Option+Arrow` VoiceOver preservation + `Ctrl+Cmd+F`/`Fn+F` blocking).                                                                                                                                 |
| PR #179 + `13e98589` + `0c7b11f4`      | Merged on `main` | `WarningNotificationManager` foreground `willPresent` (`[.banner, .list, .sound]`), `.timeSensitive` + `relevanceScore = 1` for `<= 5` minutes, opaque `WarningNoticeCoordinator` corner panel with `WarningNoticeTone` (`steady`, `closing`, `final`), and neutral black `OverlayCoordinator.warningDim`.                                                                                          |
| PR #182 (`d507289f`)                   | Merged on `main` | `SecureInputProbe` (`IsSecureEventInputEnabled()`), `EnforcementHealth.degradedSecureInput`, `lockout.secure_input_detected` audit event, `SettingsFullScreenLockoutPanel` picker in Settings → Warnings and Limits, `LockoutFocusController` ordinary-window hiding, `AutomationModeUI` allowlisting, and `MarketingCaptureTests` 100pt height fix.                                                |
| Wave 1 & Wave 2 (`immersive-warnings`) | Delivered        | Full-screen Space notice re-attachment with inline extension (`track-a-notice`), neutral black radial vignette + 10 s border pulse (`track-b-vignette`), local fallback chime + Settings toggle (`track-c-chime`), trackpad Space-swipe gesture blocking (`track-d-gestures`), coordinator/model wiring, and warning snapshot coverage. Only Wave 3 entitlement and real-Mac hardware gates remain. |

**Base branch rule for workers:** Before spawning Wave 1 worktrees, check `gh pr view 182 --json state --jq .state`. Branch from `origin/main` once PR #182 is `MERGED`, or branch from `origin/immersive-warnings` (which already sits on top of `origin/macos_fullscreen_lockout_bug`) if PR #182 is still `OPEN`.

---

## 2. Global Constraints and Guardrails for Parallel Workers

Every worker agent must obey every rule below without exception:

1. **Strict Red-Green-Refactor TDD:** Write the failing unit test first, run the targeted `xcodebuild test` command to observe failure, implement the minimum green code, and re-run the test suite to verify green. Never write production code first.
2. **Strict file ownership:** Never modify any file outside your assigned track's exclusive file list. `Curfew.xcodeproj` uses `PBXFileSystemSynchronizedRootGroup`, so new `.swift` files placed under `Curfew/` or `CurfewTests/` are compiled automatically without touching `Curfew.xcodeproj/project.pbxproj`.
3. **Preserve design decisions from `13e98589` / `0c7b11f4`:**
   - Keep `WarningNoticeCoordinator` opaque (`HorizonGlassLook.solidFill` / `SundownPalette.warmWhite`). Never switch it back to Glass, which re-samples behind the panel and flashes the previous desktop during Space switches.
   - Keep warning overlays neutral black. Never add an amber or colored screen wash over the user's workspace, and preserve `OverlayCoordinator.warningDim(opacity:reduceTransparency:)` so `FeatureBehaviorTests.warningDimIsNeutral()` stays green.
   - Never run a 60 fps `TimelineView` over a screen-sized overlay. Keep overlay views static or driven by 1 Hz stage/second changes, and use GPU-composited layer opacity for the final-10 s border pulse (static under `accessibilityReduceMotion`).
   - Keep `curfew-protocols` and cross-device sync wire formats unchanged. Keep `warningFallbackSoundEnabled` local-only in `CurfewSettings` with `decodeIfPresent` defaulting to `true`.
4. **SwiftLint and SwiftFormat hard gates (`.swiftlint.yml`):**
   - Line length: 100 chars warning / 120 chars error.
   - Function body max: 50 lines; file max: 400 lines (`OverlayCoordinator.swift` is already 395 lines — Wave 1 Track B must place `ImmersiveWarningOverlayView` in a new file `Curfew/UI/WarningOverlayView.swift`); type body max: 350 lines; max 5 parameters; max 2-member tuple; identifier length 3–40 chars.
   - Prefer `isEmpty` (`empty_count`), `{ param in` (`closure_spacing`), no explicit `.init()`, and no `?? nil`.
   - Always format and lint changed files before committing:
     ```bash
     ./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests
     ./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests --lint
     swiftlint lint --strict
     ```
5. **Storage and commit rules:**
   - Create every worktree under `/Volumes/BuildStorage/worktrees/<name>` (never on the internal drive, and never use `disk-janitor`).
   - Run `./bootstrap worktree prepare` in a new worktree if dependencies/tools need initialization.
   - Commit atomically on your track branch with `git restore --staged . && git add <paths...> && git commit -F <message-file>` using Conventional Commits (`feat`, `fix`, `chore`, `docs` — never `perf`) and one scope from `AGENTS.md`: `app`, `ci`, `docs`, `dx`, `enforcement`, `license`, `mcp`, `sync`, `ui`, or `widget`.

---

## 3. Parallel Execution Topology

```mermaid
flowchart LR
    Base["Base Branch (origin/main or origin/immersive-warnings)"] --> T1["Track A: Full-screen notice"]
    Base --> T2["Track B: Vignette overlay"]
    Base --> T3["Track C: Fallback chime"]
    Base --> T4["Track D: Trackpad gestures"]
    T1 --> W2["Wave 2: Integrator + snapshots + docs + PR"]
    T2 --> W2
    T3 --> W2
    T4 --> W2
    W2 --> W3["Wave 3: Entitlement + real-Mac hardware matrix"]
```

| Track              | Branch                                | Worktree Path                                               | Exclusive Files                                                                                                                                                                                                                              | Target Test Command                                                                                                                                                                                      |
| ------------------ | ------------------------------------- | ----------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Wave 1 · Track A   | `immersive-warnings/track-a-notice`   | `/Volumes/BuildStorage/worktrees/curfew-track-a-notice`     | `Curfew/App/Infrastructure/WarningNoticeCoordinator.swift`, `CurfewTests/App/Infrastructure/WarningNoticeCoordinatorTests.swift`                                                                                                             | `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/WarningNoticeCoordinatorTests -only-testing:CurfewTests/WarningNoticeVisibilityTests`  |
| Wave 1 · Track B   | `immersive-warnings/track-b-vignette` | `/Volumes/BuildStorage/worktrees/curfew-track-b-vignette`   | `CurfewKit/Sources/CurfewKit/Domain/WarningStage.swift`, `Curfew/UI/WarningOverlayView.swift`, `CurfewTests/App/Infrastructure/ImmersiveWarningOverlayTests.swift`                                                                           | `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/ImmersiveWarningOverlayTests -only-testing:CurfewTests/FeatureBehaviorTests`           |
| Wave 1 · Track C   | `immersive-warnings/track-c-chime`    | `/Volumes/BuildStorage/worktrees/curfew-track-c-chime`      | `CurfewKit/Sources/CurfewKit/Settings/CurfewSettingsStore.swift`, `Curfew/App/Infrastructure/WarningSoundPlayer.swift`, `Curfew/UI/Settings/SettingsEnforcementPanels.swift`, `CurfewTests/App/Infrastructure/WarningSoundPlayerTests.swift` | `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/WarningSoundPlayerTests -only-testing:CurfewTests/FullScreenSettingsPresentationTests` |
| Wave 1 · Track D   | `immersive-warnings/track-d-gestures` | `/Volumes/BuildStorage/worktrees/curfew-track-d-gestures`   | `Curfew/App/Infrastructure/LockoutKeyInterceptor.swift`, `CurfewTests/App/Infrastructure/LockoutKeyInterceptorTests.swift`                                                                                                                   | `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/LockoutKeyInterceptorTests`                                                            |
| Wave 2 · Integrate | `immersive-warnings`                  | `/Volumes/BuildStorage/worktrees/curfew-immersive-warnings` | `Curfew/App/Infrastructure/OverlayCoordinator.swift`, `Curfew/App/Model/CurfewAppModel.swift`, `Curfew/App/Model/CurfewAppModel+Lifecycle.swift`, `CurfewTests/Snapshots/LockSnapshotTests.swift`, `Documentation/*`                         | Full `CurfewTests`, Debug build, `just snapshot`, format, lint                                                                                                                                           |

---

## 4. Wave 1 — Parallel Worker Specifications

Launch Tracks A, B, C, and D concurrently in four separate agent sessions.

### Track A (`track-a-notice`): Full-Screen Warning Notice Re-Attachment, Anchoring, and Inline Extension

**Exclusive files:**

- `Curfew/App/Infrastructure/WarningNoticeCoordinator.swift`
- `CurfewTests/App/Infrastructure/WarningNoticeCoordinatorTests.swift` (new)

**Do not touch:** `OverlayCoordinator.swift`, `CurfewAppModel*.swift`, `LockSnapshotTests.swift`.

#### Red phase (`WarningNoticeCoordinatorTests.swift`)

Write tests covering:

1. `WarningNoticeCoordinator.windowConfiguration.collectionBehavior` contains `.ignoresCycle`, `.canJoinAllSpaces`, `.fullScreenAuxiliary`, and `.stationary`.
2. Pure `WarningNoticeCoordinator.noticeFrame(for:visibleFrame:safeAreaTopInset:)` anchors against `screen.frame` with notch/menu-bar top clearance so entering or leaving a full-screen Space produces consistent top-right coordinates without jumping below a shrinking `visibleFrame`.
3. Observing `NSWorkspace.activeSpaceDidChangeNotification` while notices are shown re-orders an off-Space notice window (`!window.isOnActiveSpace` or injected Space check) and stops observing after `hide()`.
4. `WarningNoticeView` exposes an inline extension button (`accessibilityIdentifier == "warning-extend"`) only when `WarningNoticeVisibility.isDismissible(state.stage) && state.canRequestExtension && !state.extensionRequestTitle.isEmpty`, and hides it for `T-5`, `T-2`, and `T-1`.

Run the targeted test command and confirm it fails before modifying `WarningNoticeCoordinator.swift`.

#### Green phase (`WarningNoticeCoordinator.swift`)

1. Add `.ignoresCycle` to `WarningNoticeCoordinator.windowConfiguration.collectionBehavior`.
2. Add pure testable `static func noticeFrame(for screenFrame: CGRect, visibleFrame: CGRect, safeAreaTopInset: CGFloat) -> CGRect` that computes `topClearance = max(max(0, screenFrame.maxY - visibleFrame.maxY), safeAreaTopInset)` (falling back cleanly in full screen where `visibleFrame.maxY == screenFrame.maxY` by preserving menu-bar/notch clearance or `safeAreaTopInset`) and anchors top-right relative to `screenFrame` with `CurfewSpacing.xLarge`. Call `noticeFrame(for: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTopInset: screen.safeAreaInsets.top)` from `noticeFrame(for:)`.
3. Add a lightweight active-Space observer registered when at least one notice window is visible and torn down in `hide()` and `deinit`. When `activeSpaceDidChangeNotification` fires on `@MainActor`, call `reattachVisibleNotices()` which re-asserts off-Space panels via `orderOut(nil)` then `orderFrontRegardless()` (injectable notification center / `isOnActiveSpace` check so unit tests stay deterministic).
4. Add to `WarningNoticeState`:
   - `var canRequestExtension = false`
   - `var extensionRequestTitle = ""`
   - `@ObservationIgnored var onRequestExtension: () -> Void = {}`
5. Extend `WarningNoticeCoordinator.update(...)` with **defaulted** parameters so Wave 2 can wire `OverlayCoordinator` later without breaking compilation during Wave 1:
   - `canRequestExtension: Bool = false`
   - `extensionRequestTitle: String = ""`
   - `onRequestExtension: (() -> Void)? = nil`
6. In `WarningNoticeView`, when `WarningNoticeVisibility.isDismissible(state.stage)` is true, stack or group actions cleanly on the trailing side: render the `.bordered` extension button (`state.extensionRequestTitle`, invoking `state.onRequestExtension()`, `.accessibilityIdentifier("warning-extend")`) beside or above `Dismiss` when `state.canRequestExtension && !state.extensionRequestTitle.isEmpty`, ensuring the `30:00` countdown text never clips inside `WarningNoticeCoordinator.size`.

---

### Track B (`track-b-vignette`): Immersive Peripheral Warning Overlay (`WarningStage` + `WarningOverlayView`)

**Exclusive files:**

- `CurfewKit/Sources/CurfewKit/Domain/WarningStage.swift`
- `Curfew/UI/WarningOverlayView.swift` (new)
- `CurfewTests/App/Infrastructure/ImmersiveWarningOverlayTests.swift` (new)

**Do not touch:** `OverlayCoordinator.swift`, `FeatureBehaviorTests.swift`, `LockSnapshotTests.swift`.

#### Red phase (`ImmersiveWarningOverlayTests.swift`)

Write tests covering:

1. `WarningStage.overlayOpacity` retains exact existing values (`0`, `0.10`, `0.25`, `0.40`, `1.0`).
2. New `WarningStage` properties:
   - `showsEntryShimmer`: `true` for `.thirtyMinutes` and `.fifteenMinutes`, `false` elsewhere.
   - `vignetteCenterOpacity`: strictly non-decreasing (`0` for `.none`/`.thirtyMinutes`/`.fifteenMinutes`, small e.g. `0.02` at `.fiveMinutes`, `0.08` at `.twoMinutes`, `0.18` at `.oneMinute`, `1.0` at `.lockout`) and `<= vignetteEdgeOpacity`.
   - `vignetteEdgeOpacity`: `0` for `.none`/`.thirtyMinutes`/`.fifteenMinutes`, `0.24` at `.fiveMinutes`, `0.42` at `.twoMinutes`, `0.62` at `.oneMinute`, `1.0` at `.lockout`.
   - `showsFinalBorder`: `true` only for `.oneMinute`.
3. Pure `ImmersiveWarningOverlayPolicy` (exposed `internal` in `WarningOverlayView.swift`):
   - `shouldAnimateEntryShimmer(stage:reduceMotion:)`: `true` only for `.thirtyMinutes`/`.fifteenMinutes` when `!reduceMotion`.
   - `shouldPulseFinalBorder(stage:secondsRemaining:reduceMotion:)`: `true` only when `stage == .oneMinute && (1 ... 10).contains(secondsRemaining) && !reduceMotion`.
   - `finalBorderOpacity(secondsRemaining:pulsePhase:reduceMotion:reduceTransparency:)`: steady visible border under `reduceMotion == true` or `secondsRemaining > 10`; oscillates between two bounded opacities when pulsing; uses high-contrast solid border opacity under `reduceTransparency == true`.

Run the targeted test command and confirm failure first.

#### Green phase

1. Add `showsEntryShimmer`, `vignetteCenterOpacity`, `vignetteEdgeOpacity`, and `showsFinalBorder` to `WarningStage.swift`. Keep `overlayOpacity` unchanged.
2. Create `Curfew/UI/WarningOverlayView.swift` containing:
   - `@Observable @MainActor final class WarningOverlayState` (`var stage: WarningStage = .none`, `var secondsRemaining: Int = 0`, `var entryGeneration: Int = 0`).
   - `enum ImmersiveWarningOverlayPolicy` implementing the pure policy helpers tested above.
   - `struct ImmersiveWarningOverlayView: View`:
     - Under `accessibilityReduceTransparency`: neutral dark peripheral dim + solid high-contrast perimeter `Rectangle().strokeBorder(...)` when `stage.showsFinalBorder` or edge opacity > 0 (respecting neutral black from `13e98589`, zero amber cast).
     - Default transparency: neutral black `RadialGradient` spanning from `stage.vignetteCenterOpacity` at center to `stage.vignetteEdgeOpacity` at screen corners so work stays legible in the center while the periphery closes in.
     - During `T-30` / `T-15` entry (`entryGeneration` change when `!reduceMotion`): a single non-repeating 2-second top-edge neutral soft-white shimmer strip (6 pt tall at top edge fading from `0.35` to `0`, triggered via `.task(id: state.entryGeneration)`), completely skipped when `reduceMotion` is true.
     - During `.oneMinute` (`showsFinalBorder`): crisp perimeter frame (`SundownPalette.warmWhite.opacity(...)` inset border), gently breathing via `.opacity(...)` `.animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: isPulsing)` only during the final 10 seconds when `!reduceMotion` (no 60 fps `TimelineView`).

---

### Track C (`track-c-chime`): Fallback Warning Chime and Local Settings Toggle

**Exclusive files:**

- `CurfewKit/Sources/CurfewKit/Settings/CurfewSettingsStore.swift`
- `Curfew/App/Infrastructure/WarningSoundPlayer.swift` (new)
- `Curfew/UI/Settings/SettingsEnforcementPanels.swift`
- `CurfewTests/App/Infrastructure/WarningSoundPlayerTests.swift` (new)

**Do not touch:** `CurfewAppModel*.swift`, `curfew-protocols`.

#### Red phase (`WarningSoundPlayerTests.swift`)

Write tests covering:

1. `CurfewSettings` JSON decoding without `warningFallbackSoundEnabled` defaults to `true`, and encoding/decoding with `false` round-trips `false`.
2. `WarningSoundPolicy` (`enum WarningSoundCue: Equatable { case fiveMinutes, oneMinute, finalTenSeconds }`):
   - Returns `nil` when `enabled == false` or `notificationsAuthorized == true`.
   - Returns `nil` for `.none`, `.thirtyMinutes`, `.fifteenMinutes`, `.twoMinutes`, and `.lockout`.
   - Emits `.fiveMinutes`, `.oneMinute`, and `.finalTenSeconds` (when `stage == .oneMinute && (1 ... 10).contains(secondsRemaining)`) at most once each per `dayToken`, resetting when `dayToken` advances.
3. `SystemWarningSoundPlayer` with injected authorization reader + sound playback closure fires only when `WarningSoundPolicy` permits and does not repeat on consecutive ticks for the same cue.

Run the targeted test command and confirm failure first.

#### Green phase

1. In `CurfewSettingsStore.swift`, add `public var warningFallbackSoundEnabled: Bool` defaulting to `true` across `CodingKeys`, memberwise `init` (default parameter `warningFallbackSoundEnabled: Bool = true`), and `init(from:)` using `decodeIfPresent(Bool.self, forKey: .warningFallbackSoundEnabled) ?? true`. Leave existing `.default` static preset working seamlessly.
2. Create `Curfew/App/Infrastructure/WarningSoundPlayer.swift`:
   - `WarningSoundCue`, `WarningSoundPolicy`, `protocol WarningSoundPlaying: AnyObject` with `func update(enabled: Bool, stage: WarningStage, secondsRemaining: Int, now: Date)`, `NoOpWarningSoundPlayer`, and `@MainActor final class SystemWarningSoundPlayer: WarningSoundPlaying`.
   - `SystemWarningSoundPlayer` refreshes `UNUserNotificationCenter.current().notificationSettings()` asynchronously when entering warning stages (cached on `@MainActor`, defaulting conservatively to `true` until checked unless explicitly `.denied`), and plays a subtle `NSSound(named: NSSound.Name("Tink"))` at `volume = 0.35` via injected `playSound: (WarningSoundCue) -> Void` (defaulting to the macOS system sound, no-op in `RuntimeEnvironment.isUnitTestHost`).
3. In `Curfew/UI/Settings/SettingsEnforcementPanels.swift`, add a `SettingsToggleRow` inside `SettingsWarningPanel`'s `SettingsGroup("Warnings")` bound to `$model.settings.warningFallbackSoundEnabled`, placed right below or above the DisclosureGroup, titled `"Play chime when notifications are off"` with detail `"Sounds a soft chime in the last five minutes if macOS blocks warning banners."`.

---

### Track D (`track-d-gestures`): Trackpad Space-Swipe Gesture Interception During Lockout

**Exclusive files:**

- `Curfew/App/Infrastructure/LockoutKeyInterceptor.swift`
- `CurfewTests/App/Infrastructure/LockoutKeyInterceptorTests.swift`

**Do not touch:** `LockoutFocusController.swift`, `LockoutCoverageMonitor*.swift`.

#### Red phase (`LockoutKeyInterceptorTests.swift`)

Add a `LockoutGesturePolicyTests` struct verifying:

1. `LockoutGesturePolicy.gestureEventTypeRawValue == 29` (`NSEvent.EventType.gesture`).
2. `LockoutGesturePolicy.shouldBlockEventType(29) == true`.
3. `LockoutGesturePolicy.shouldBlockEventType(CGEventType.scrollWheel.rawValue) == false`, `leftMouseDown` is `false`, `mouseMoved` is `false`, and `keyDown` is `false`.
4. `LockoutKeyInterceptor.lockoutEventMask` includes bits for `.keyDown`, `.flagsChanged`, and `LockoutGesturePolicy.gestureEventTypeRawValue`, and explicitly excludes `.mouseMoved` and `.scrollWheel`.

Run the targeted test command and confirm failure first.

#### Green phase (`LockoutKeyInterceptor.swift`)

1. Add `enum LockoutGesturePolicy` with `static let gestureEventTypeRawValue: UInt32 = 29` and `static func shouldBlockEventType(_ rawValue: UInt32) -> Bool` returning `rawValue == gestureEventTypeRawValue`.
2. Add `static var lockoutEventMask: CGEventMask` on `LockoutKeyInterceptor` combining `.keyDown`, `.flagsChanged`, and `LockoutGesturePolicy.gestureEventTypeRawValue` (never `.mouseMoved`), and use it in `installTap()`.
3. Update `eventCallback` so `LockoutGesturePolicy.shouldBlockEventType(type.rawValue)` returns `nil` cleanly before the keycode check. Keep `TapPortBox` and `CGEvent.tapEnable` re-enabling untouched.

---

## 5. Wave 2 — Integrator Workflow (`wave-2-integrate`)

Execute Wave 2 only after all four Wave 1 tracks report green targeted tests, clean format/lint, and clean commits on their branches.

1. **Create integration worktree on latest base:**
   - Check `gh pr view 182 --json state --jq .state`. If `MERGED`, run `git fetch origin` and create `/Volumes/BuildStorage/worktrees/curfew-immersive-warnings-integrate` from `origin/main`; otherwise cherry-pick onto `origin/immersive-warnings` and rebase after PR #182 lands.
2. **Cherry-pick or merge the 4 Wave 1 commits in order:** Track A, Track B, Track C, Track D. Zero file overlaps exist between the four tracks.
3. **Wire integration points (Wave 2 exclusive files):**
   - `Curfew/App/Infrastructure/OverlayCoordinator.swift`:
     - Replace `WarningTintState` and the private `WarningOverlayView` with Track B's `WarningOverlayState` and `ImmersiveWarningOverlayView(state:)`.
     - Pass `stage: state.warningStage`, `secondsRemaining`, `canRequestExtension: state.canRequestExtension && model.extensionsRemaining > 0`, `extensionRequestTitle: model.extensionRequestTitle`, and `onRequestExtension: { [weak model] in model?.requestExtension() }` into `noticeCoordinator.update(...)` and `showWarningWindows(...)`.
     - Show warning windows across `.thirtyMinutes` and `.fifteenMinutes` as well (for the 2 s entry shimmer, keeping center clear because vignette opacities are `0` at those stages) and `.fiveMinutes`/`.twoMinutes`/`.oneMinute`. Preserve `OverlayCoordinator.warningDim(opacity:reduceTransparency:)`.
     - Ensure `OverlayCoordinator.swift` remains `<= 400` lines for strict SwiftLint.
   - `Curfew/App/Model/CurfewAppModel.swift` & `Curfew/App/Model/CurfewAppModel+Lifecycle.swift`:
     - Inject `warningSoundPlayer: (any WarningSoundPlaying)? = nil` on `CurfewAppModel` (default `NoOpWarningSoundPlayer()` when `RuntimeEnvironment.isUnitTestHost`, else `SystemWarningSoundPlayer()`).
     - Call `warningSoundPlayer.update(enabled: settings.warningFallbackSoundEnabled, stage: state.warningStage, secondsRemaining: secondsRemaining, now: currentTime)` during `.warning` right after `notificationManager.update(...)` in `tick()`.
   - `CurfewTests/Snapshots/LockSnapshotTests.swift`:
     - Add snapshot renders for `T-30` and `T-15` notices showing `"15 more minutes"` inline beside `"Dismiss"`.
     - Add `testRenderWarningOverlays()` rendering 1440x900 PNGs of `ImmersiveWarningOverlayView` for `T-5`, `T-2`, `T-1`, `T-10s`, and Reduce Transparency (`build/screenshots/curfew-warning-*.png`).
   - `Documentation/fullscreen-lockout-and-warnings.md` and `Documentation/todos.md`:
     - Document the neutral black radial vignette, inline notice extension action, fallback chime setting/behavior, and trackpad gesture blocking.
     - Update checkbox `[x]` for `"Add immersive Horizon dusk warning visuals and optional fallback chimes."` in `Documentation/todos.md`.
4. **Full Verification Gate:**
   ```bash
   ./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests
   ./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests --lint
   swiftlint lint --strict
   xcodebuild build -project Curfew.xcodeproj -scheme Curfew -configuration Debug -destination 'platform=macOS'
   xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests
   just snapshot
   ```
   Inspect every generated `curfew-notice-*.png` and `curfew-warning-*.png` screenshot visually before opening the PR.
5. **Open PR, attach screenshots, merge on green, and clean up:**
   - Ensure the PR branch is rebased onto `origin/main` (including PR #182) before opening/merging.
   - Follow `github-workflow` rules (no test counts, no phase/wave labels, use `## TL;DR`, `## Changes`, `## Follow-ups and Next Work`).
   - Watch CI + merge in the background: `gh pr checks <n> --watch --fail-fast && gh pr merge <n> --rebase`.
   - Remove all Wave 1 and Wave 2 worktrees and branches once merged.

---

## 6. Wave 3 — External Entitlement and Physical Hardware Release Gates

These cannot be completed headlessly inside a single Wave 1 worker and stay open until signed-build release testing on a physical Mac:

1. **Production time-sensitive notification entitlement:**
   - Add `<key>com.apple.developer.usernotifications.time-sensitive</key><true/>` to `Curfew/Curfew.entitlements` and `Curfew/Curfew-Release.entitlements`.
   - Enable the Time Sensitive Notifications capability for `studio.hypertext.apps.curfew` in the Apple Developer portal, regenerate provisioning profiles, and install updated profile secrets before archiving.
2. **Real-Mac signed-build hardware acceptance matrix:**
   - Native full-screen (Safari, Xcode, Terminal) covered across lock entry and mid-warning entry (`T-10s`).
   - macOS Split View (two tiled full-screen apps).
   - Multi-monitor with "Displays have separate Spaces" enabled and disabled.
   - Focus / Do Not Disturb active with Notifications allowed vs. denied (confirming `.timeSensitive` banner or fallback chime fires).
   - Terminal Secure Keyboard Entry active during lockout (confirming `.degradedSecureInput` health warning + audit line, without false Accessibility prompt).
   - Keynote / VLC full-screen presentation mode covered at `lockoutWindowLevel`.
   - 3-finger / 4-finger trackpad Space swipes blocked while locked.
   - VoiceOver `Ctrl+Option+Arrow` navigation and Accessibility Keyboard / Zoom / Raycast HUD coexistence during lockout.

---

## 7. Ready-to-Paste Prompts for Gemini Hydrogen Workers

Copy and send one prompt per worker session simultaneously (replacing `<BASE_BRANCH>` with `origin/main` once PR #182 merges, or `origin/immersive-warnings` right now):

### Worker A (`track-a-notice`)

> Execute **Wave 1 · Track A (`track-a-notice`)** from `Documentation/internal/fullscreen-lockout-and-warnings-plan.md` in repo `/Users/williecubed/Projects/TheHypertextStudio/curfew`. Create worktree `/Volumes/BuildStorage/worktrees/curfew-track-a-notice` on branch `immersive-warnings/track-a-notice` from `<BASE_BRANCH>` and run `./bootstrap worktree prepare` if needed. Follow Red-Green-Refactor strictly, touch ONLY `Curfew/App/Infrastructure/WarningNoticeCoordinator.swift` and `CurfewTests/App/Infrastructure/WarningNoticeCoordinatorTests.swift`, pass SwiftFormat (`--lint`), `swiftlint lint --strict`, and `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/WarningNoticeCoordinatorTests -only-testing:CurfewTests/WarningNoticeVisibilityTests`, then commit atomically on `immersive-warnings/track-a-notice` and report your commit hash and test output.

### Worker B (`track-b-vignette`)

> Execute **Wave 1 · Track B (`track-b-vignette`)** from `Documentation/internal/fullscreen-lockout-and-warnings-plan.md` in repo `/Users/williecubed/Projects/TheHypertextStudio/curfew`. Create worktree `/Volumes/BuildStorage/worktrees/curfew-track-b-vignette` on branch `immersive-warnings/track-b-vignette` from `<BASE_BRANCH>` and run `./bootstrap worktree prepare` if needed. Follow Red-Green-Refactor strictly, touch ONLY `CurfewKit/Sources/CurfewKit/Domain/WarningStage.swift`, `Curfew/UI/WarningOverlayView.swift`, and `CurfewTests/App/Infrastructure/ImmersiveWarningOverlayTests.swift`, keep warnings neutral black (no amber wash) with zero 60 fps `TimelineView`, pass SwiftFormat (`--lint`), `swiftlint lint --strict`, and `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/ImmersiveWarningOverlayTests -only-testing:CurfewTests/FeatureBehaviorTests`, then commit atomically on `immersive-warnings/track-b-vignette` and report your commit hash and test output.

### Worker C (`track-c-chime`)

> Execute **Wave 1 · Track C (`track-c-chime`)** from `Documentation/internal/fullscreen-lockout-and-warnings-plan.md` in repo `/Users/williecubed/Projects/TheHypertextStudio/curfew`. Create worktree `/Volumes/BuildStorage/worktrees/curfew-track-c-chime` on branch `immersive-warnings/track-c-chime` from `<BASE_BRANCH>` and run `./bootstrap worktree prepare` if needed. Follow Red-Green-Refactor strictly, touch ONLY `CurfewKit/Sources/CurfewKit/Settings/CurfewSettingsStore.swift`, `Curfew/App/Infrastructure/WarningSoundPlayer.swift`, `Curfew/UI/Settings/SettingsEnforcementPanels.swift`, and `CurfewTests/App/Infrastructure/WarningSoundPlayerTests.swift`, keep `warningFallbackSoundEnabled` local-only with backward-compatible `decodeIfPresent` defaulting to `true`, pass SwiftFormat (`--lint`), `swiftlint lint --strict`, and `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/WarningSoundPlayerTests -only-testing:CurfewTests/FullScreenSettingsPresentationTests`, then commit atomically on `immersive-warnings/track-c-chime` and report your commit hash and test output.

### Worker D (`track-d-gestures`)

> Execute **Wave 1 · Track D (`track-d-gestures`)** from `Documentation/internal/fullscreen-lockout-and-warnings-plan.md` in repo `/Users/williecubed/Projects/TheHypertextStudio/curfew`. Create worktree `/Volumes/BuildStorage/worktrees/curfew-track-d-gestures` on branch `immersive-warnings/track-d-gestures` from `<BASE_BRANCH>` and run `./bootstrap worktree prepare` if needed. Follow Red-Green-Refactor strictly, touch ONLY `Curfew/App/Infrastructure/LockoutKeyInterceptor.swift` and `CurfewTests/App/Infrastructure/LockoutKeyInterceptorTests.swift`, never register `.mouseMoved` in the tap mask, pass SwiftFormat (`--lint`), `swiftlint lint --strict`, and `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/LockoutKeyInterceptorTests`, then commit atomically on `immersive-warnings/track-d-gestures` and report your commit hash and test output.
