# Full-screen Lockout and Immersive Warnings Implementation Plan

> **For agentic workers:** Pass 1 foundational types (`OverlayPanel`, `FullScreenLockoutMode`, `LockoutCoverageEvaluator`, `LockoutShortcutPolicy` VoiceOver/fullscreen fixes, and this plan) are complete. Execute Pass 2 in three waves using Red-Green-Refactor TDD, SwiftFormat, `swiftlint lint --strict`, and atomic commits (`git restore --staged . && git add <paths> && git commit -F <file>`).

**Goal:** Ensure pre-lockout warnings reach the user across Focus modes and full-screen Spaces, and ensure live AppKit/WindowServer wiring closes every full-screen lockout bypass without disturbing assistive apps or steady-state performance.

**Spec:** [Full-screen lockout coverage and immersive warnings](../fullscreen-lockout-and-warnings.md) and [coverage flow diagram](../fullscreen-coverage-flow.mmd).

## Global Constraints

- Follow Red-Green-Refactor strictly: write and run the failing test before editing production code.
- Keep `CurfewKit` cross-device sync and `curfew-protocols` schemas unchanged. `FullScreenLockoutMode` and warning sound preferences remain local-only.
- Respect `CoverageVerificationBudget`: never poll `CGWindowListCopyWindowInfo` on steady idle ticks, never run synchronous AX calls on `@MainActor`, and never register `.mouseMoved` in `CGEventTap`.
- Update `Documentation/todos.md` and `Documentation/todo-test-matrix.md` with every delivered package.

---

## Wave 1: Pure domain, health, and notification contracts (parallelizable)

### WP-1: Immersive warning model and copy (`CurfewKit`)
- **Files:** `CurfewKit/Sources/CurfewKit/Domain/WarningStage.swift`, `CurfewKit/Sources/CurfewKit/Domain/VoicePack.swift`, `CurfewTests/App/Model/CurfewTests.swift`
- **Red tests:** Assert `WarningStage` vignette intensity, edge-shimmer eligibility (`T-30`, `T-15`), final-60 s / final-10 s escalation helpers, and `VoicePack` inline extension/dismiss copy rules.
- **Green work:** Add pure presentation helpers on `WarningStage` and `VoicePack`; keep `WarningStage.overlayOpacity` backward-compatible for existing tests.

### WP-2: Time-sensitive and foreground notifications
- **Files:** `Curfew/App/Infrastructure/WarningNotificationManager.swift`, `CurfewTests/App/Infrastructure/FeatureBehaviorTests.swift`
- **Red tests:** Assert `T-30`/`T-15` emit `.active` interruption level, `T-5`/`T-2`/`T-1` emit `.timeSensitive` with `relevanceScore == 1.0`, and `userNotificationCenter(_:willPresent:)` returns `[.banner, .list, .sound]`.
- **Green work:** Extend `WarningNotificationPayload` with `interruptionLevel` and `relevanceScore`, map them in `notificationContent(for:)`, and implement `willPresent`.

### WP-3: `LockoutKeyInterceptor` gestures, uncovered-input swallow, and Secure Input probe
- **Files:** `Curfew/App/Infrastructure/LockoutKeyInterceptor.swift`, `CurfewTests/App/Infrastructure/LockoutKeyInterceptorTests.swift`
- **Red tests:** Add tests for `SecureInputProbing` injection, lock-free uncovered-input blocking toggle (`shouldSwallowNonCurfewInput` only while recovering an uncovered display), and gesture interception policy.
- **Green work:** Add `SecureInputProbing` (`IsSecureEventInputEnabled()`), add trackpad gesture (`CGEventType(rawValue: 29)`) blocking during lockout, and gate blanket non-Curfew input dropping behind an atomic flag driven strictly by `LockoutCoverageEvaluator` Stages 1–3.

### WP-4: Coverage-blocked health and additive audit events
- **Files:** `Curfew/App/Infrastructure/EnforcementHealth.swift`, `CurfewKit/Sources/CurfewKit/Storage/AuditEvent.swift`, `CurfewTests/App/Infrastructure/EnforcementHealthTests.swift`
- **Red tests:** Assert health precedence for `.degradedCoverageBlocked(bundleID:)` and `.degradedSecureInput`, non-empty banner/popover copy, and encoding of new `AuditEventType` cases (`lockout.coverage_degraded`, `lockout.escalation_triggered`, `lockout.secure_input_detected`).
- **Green work:** Extend `EnforcementHealth.resolve(...)` and `AuditEventType` (append-only, schema version 1 unchanged).

---

## Wave 2: Live AppKit overlays, immersive views, and Space/adapter wiring

### WP-5: Immersive warning vignette, corner notice upgrade, and fallback chime
- **Depends on:** WP-1, WP-2
- **Files:** `Curfew/App/Infrastructure/OverlayCoordinator.swift`, `Curfew/App/Infrastructure/WarningNoticeCoordinator.swift`, new `Curfew/App/Infrastructure/WarningSoundPlayer.swift`, `Curfew/UI/SettingsView+EnforcementPanels.swift`, `CurfewTests/Snapshots/LockSnapshotTests.swift`
- **Red tests:** Assert `WarningNoticeCoordinator` anchors against `screen.frame` with notch clearance, exposes inline extension action when `canRequestExtension` is true, and respects Reduce Motion/Transparency; test `WarningSoundPlayer` suppression rules when notifications are authorized vs. denied.
- **Green work:** Replace flat `WarningOverlayView` with Horizon dusk radial vignette, `T-30`/`T-15` 2 s top shimmer, and GPU-composited final-10 s border pulse; add `FullScreenLockoutMode` picker and fallback chime toggle to Settings.

### WP-6: Live `LockoutCoverageVerifier`, Space observers, and Stage 2–3 adapters
- **Depends on:** WP-3, WP-4
- **Files:** `Curfew/App/Infrastructure/LockoutFocusController.swift`, `Curfew/App/Model/CurfewAppModel+Reassertion.swift`, `Curfew/App/Infrastructure/OverlayCoordinator.swift`, new `Curfew/App/Infrastructure/LockoutCoverageVerifier.swift`, `CurfewTests/App/Infrastructure/LockoutFocusControllerTests.swift`
- **Red tests:** Drive `LockoutCoverageVerifier` and `LockoutFocusController` with injected `WindowListReading`, `AXFullScreenExiting`, `AppHiding`, and `ScreenSaverBackstop` spies; verify ordinary Main/Settings windows order out on lockout entry and restore on unlock without toggling `.regular` activation policy.
- **Green work:** Replace `NSApp.activate(ignoringOtherApps: true)` with `NSApp.activate()`, observe `activeSpaceDidChangeNotification` and `didActivateApplicationNotification`, execute `AXFullScreen = false` off `@MainActor` with `0.25 s` timeout, and wire `RestSaverLauncher` as Stage 3 backstop.

---

## Wave 3: Documentation, automated gates, and signed-build acceptance

### WP-7: Final doc sync, `just snapshot`, and real-Mac acceptance matrix
- **Depends on:** WP-5, WP-6
- **Checks:**
  - `./scripts/swiftformat.sh Curfew CurfewTests CurfewUITests CurfewKit/Sources CurfewKit/Tests --lint`
  - `swiftlint lint --strict`
  - `xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests`
  - `just snapshot` review for `T-30`, `T-5`, `T-1`, `T-10s`, Reduce Motion, and Reduce Transparency.
  - Signed-build acceptance on real hardware: native full-screen (Safari, Xcode, Terminal), Split View, multi-monitor separate Spaces, Focus/DND + denied Notifications warnings, entering full-screen at `T-10s`, Terminal Secure Keyboard Entry, Keynote/VLC presentation mode, trackpad Space swipes, VoiceOver `Ctrl+Option+Arrow` navigation during lockout, and Zoom/Raycast HUD coexistence.
