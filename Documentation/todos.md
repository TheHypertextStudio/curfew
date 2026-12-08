# Curfew Implementation TODOs

## Helper handoff after an app replacement

Design: [background enforcement](background-enforcement.md), "App replacement". The local supervisor health record gains an optional `bundleVersion`. No wire or XPC shapes change.

- [x] Restart the daemon and supervisor from a replaced app bundle once the new bundle is verified, without an administrator password. Keep the running helper during a lockout, for a missing, partial, unsigned or foreign bundle, and while a shutdown is pending.
- [x] Repair helpers that cannot restart themselves: re-register an outdated or silent supervisor and an unreachable daemon, outside a warning or lockout, at most once per app version.
- [x] Refuse `--unregister-background-service` while a lockout deadline is running.
- [ ] Run the [upgrade handoff release gate](RELEASE.md#upgrade-handoff-release-gate) on a signed build, including whether re-registering an approved daemon asks for approval again.
- [x] Remove the daemon plists' `KeepAlive.PathState` condition. Nothing wrote the `lockout-active` file it watched.
- [x] Quit an app that keeps running after its bundle was replaced, so the supervisor opens the new version. It waits for the lockout, warning or open window to end.
- [ ] Let a new app reach the old daemon during a lockout. A manual copy and relaunch then can end in a shutdown.

Rollback: revert the handoff commits. Earlier builds ignore the added health field and the two repair preference keys.

## Local supervisor and daemon clock recovery

Design: [background enforcement](background-enforcement.md), "Clock recovery". No wire, persisted or XPC shapes change.

- [x] Preserve the missing-supervisor warning grace through backward clock corrections, including repeated corrections inside the five-second health poll.
- [x] Preserve the daemon heartbeat timeout through observed backward corrections. A future persisted stamp loaded after a restart gets the normal grace, and a committed authenticated arm or heartbeat starts a fresh grace even when the clock repeats its timestamp. Rejected or uncommitted requests never refresh the age. The legacy file path also compares file identity, so an atomic replacement at the same timestamp counts as fresh.
- [x] Resume app heartbeat delivery immediately after a backward correction, then return to the thirty-second cadence. The app and its tests share one `HeartbeatDeliveryPolicy`.
- [ ] Verify a backward clock change on a signed build with the installed helper during a real lockout.

Rollback: revert the clock-recovery commit. Raw heartbeat timestamps and persisted state keep their format, so earlier builds read them unchanged.

## Sunrise gate, steps and hooks

Design: the Horizon launch design, "Sunrise", and [rest experience features](rest-experience-features.md) "Sunrise gate". Steps and the picked Shortcut are local to this Mac; no wire or sync format changes.

- [x] Order Sunrise steps (last night's note, the one thing, readiness, the person's own questions), each on or off and required or skippable, with the note never required. Existing morning prompts migrate as steps in their order; prompts added or removed elsewhere join or leave the list.
- [x] Show the gate at unlock and on the first use of the day after a cold start or relaunch while the morning is unanswered: "Morning.", last night's note, "What is today for?" and "Start the day". Answers save through the morning reflection, so Today (`sunriseOneThingToday`) and the Journal read the one thing. Required steps hold; any non-empty text satisfies them; a gate whose pages cannot be read still offers "Start the day".
- [x] Plan no wake while Curfew is off or when a night unlocks into a day off, and release the display hold at unlock when there is no gate to show.
- [x] Run one picked Shortcut after the gate through `/usr/bin/shortcuts`, with the one thing as text input, never blocking release; a failure is mentioned once on Today. App Intents return today's one thing and whether Sunrise is complete.
- [x] Give Sunrise its own Settings pane (steps, Shortcut, wake, lead, battery, status sentence with a time, auto-shutdown warning) and remove the Sunrise section from Rest Screen settings.
- [x] Call the morning Sunrise everywhere a person sees it: Journal rows, exports, the command line, Settings and accessibility labels.
- [ ] Verify on hardware: self-wake from sleep with the installed helper on power and battery, the gate's focus and VoiceOver order on a real lock, Shortcut runs from the signed app, and the release fade.

Rollback: revert the Sunrise commits. Saved steps live under one local defaults key and are ignored by earlier builds; morning prompts and reflections keep their format.

## Rest customization, native screensaver and Sunrise

Design: [rest experience features](rest-experience-features.md). Delivery: [implementation plan](internal/rest-experience-features-plan.md). Keep appearance local to this Mac, presentation independent of enforcement, and production activation/public installer publication held.

- [-] Establish local appearance persistence, safe migration defaults and deterministic shared scene inputs. Preference contracts cover independent wake/battery/message opt-ins, Unicode message limits, image references, color/focal bounds and separate local storage. Persistence, normalization and sync isolation pass their package contracts; native settings acceptance remains separate.
- [-] Resolve neutral, read-only shared scene snapshots and deterministic scheduled Sunrise boundaries from absolute timestamps; temporal contracts provide failing-first coverage, with package contracts passing and rendered integration still required. The actual rest-view getter now retains only scheduled interval dates after native tests observed a remote-deadline fallback; missing scheduled context stays neutral. Strict lint covers the feature’s shared core and package contract tests as well as app and visual sources; helper extraction preserves existing policies and public phase aliases. Presentation contains no restriction authority.
- [-] Add the Rest Screen destination, shared atmosphere/clock renderer, live preview, local palette/color/clock/message controls and independent Sunrise opt-ins. The actual settings-navigation test supplies failing-first evidence. Image ownership contracts now run with the shared visual package. The owned importer downsamples JPEG/PNG/HEIC, strips source metadata, caps encoded size, and loads the bounded owned copy off the main actor. Settings and real rest screens share image/focal rendering. Import/removal and neutral-fallback package contracts pass after observed failures; Native settings coverage reveals each privacy and power opt-in before checking its exact off value, including controls below the initial viewport. Native settings default-safety coverage passes. Use shared warm foreground/scrim roles in both renderers and adaptive settings ink. Complete preset/accessibility acceptance remains required.
- [-] Implement bounded privacy-safe companion export after observed contract failures, then deliver the independently versioned native companion, bounded presentation/image exchange, actual host readback and explicit installation/update/removal actions. The actual packaged-bundle test observed a nil resource before adding the macOS 26 universal companion target, independent version metadata and app resource embedding. Companion-specific version/build variables prevent archive-wide app version overrides from changing the companion identity; source guards cover both configurations. Release-source checks keep app/widget/cask versions aligned while validating both companion configurations separately. The embedded native bundle loads with a ScreenSaverView principal class on the current test host. Xcode destination builds are native slices; universal arm64/x86_64 acceptance is enforced separately against the signed distribution artifact, not inferred from source settings or a Debug load. Actual screensaver process lifecycle acceptance remains required. Storage now implements separate appearance/image and occurrence publication with a fresh readback nonce per verification attempt after observed contract failures. Defaults-adapter contracts now precede module-specific persistence, bounded ImageIO metadata and fresh nonce acknowledgement; the adapter now composes the bounded presentation store after actual metadata/publication failures. Module-specific ScreenSaverDefaults, explicit synchronization and metadata-only image checks pass their package contracts; actual process readback remains separate. Explicit installer/version/removal contracts and real settings affordance tests precede setup actions; the native settings test observed the missing setup action before adding explicit install/update, Settings and confirmed recoverable removal controls. The native metadata/action contracts observed missing version states and request effects before implementing bounded metadata inspection, explicit request receipts and owned-only removal. Setup path comparisons use explicit canonical-path locals so both source formatter versions preserve identical guards. All native metadata/action contracts and the setup-affordance UI test pass. Actual installation, System Settings selection and process loading remain unverified.
- [-] Implement presentation-only idle/return policy after observed contract failures, then coordinate idle/explicit screensaver entry and authenticated return without losing drafts, native hosts or restriction authority. A review-identified return-before-launch-completion race failed its regression before the policy was corrected; the policy regression now passes; actual host readback remains required.
- [-] Validate pure Sunrise plans for timing, power policy, replacement and scoped cancellation using failing-first contracts; integrate authenticated helper scheduling and bounded display delivery separately. Pure planning contracts pass; the injected durable scheduler now implements recovery identity, native rejection and battery-transition cancellation after observed failures. Scheduler package contracts pass. Authenticated helper-boundary contracts observed failures before implementing serialized validation, cancellation and uninstall cleanup with injected power effects. Bounded display delivery now implements the injected lifecycle policy after observed failures: half-open presentation window, owned assertions, deadline replacement, battery dual consent, dismissal and retryable errors. Native C-function adapter contracts precede fixed-owner event validation, exact cancellation, bounded assertion timeouts, conservative power-source checks and retryable owned-ID cleanup; the adapter now validates identity/timing and owns retryable assertion cleanup after actual fake-function failures. Dormant native IOKit closures have source implementation but are not yet composed into app or helper. Native adapters and physical acceptance remain separate. Durable filesystem-journal contracts precede bounded no-follow reads, descriptor ownership validation, atomic private replacement and scoped cancellation-identity removal; the journal now implements protected-parent and descriptor validation with atomic private-file replacement after actual filesystem contract failures. Crash durability and privileged composition remain separate acceptance. Regression contracts also cover future schedules before enforcement and scheduled Sunrise under an unlimited account restriction; the presentation UUID is independent of the active restriction UUID, and wake presentation must not create, extend or release enforcement records. The helper validates the authenticated caller’s fixed-owner, finite future wake and integral 5–60 minute lead plus five-minute hold without consulting restriction state; scheduler battery checks and scoped cancellation remain intact. Independent-schedule helper contracts pass. Native scheduling, durable recovery and physical acceptance remain required.
- [-] Bridge validated companion presentation into the shared renderer without exporting local image ownership or operational preferences. Contracts observed visual/date parity failures before implementing the validated visual-only bridge. Image selection is preserved without manufacturing a local filename; message consent and operational-switch isolation remain intact. Visual bridge contracts pass; actual host rendering remains required.
- [-] Coordinate optional Sunrise helper requests and independent display delivery through the existing app lifecycle. Contracts observed missing status, replacement, battery cancellation, cleanup and asynchronous sequencing before implementing the initial coordinator. The helper-latency regression observed inactive display delivery while replacement was suspended; eligible local display effects now execute before any asynchronous helper wait. Helper ownership stays serialized, and stale completion cannot replay an expired display window. The coordinator and latency package contracts pass. Actual lifecycle and installed-helper acceptance remain separate. No new timer or background automation is introduced.
- [-] Prepare saver session lifecycle and cache contracts before consuming presentation in the native host. Cover fresh nonce acknowledgement, failed acknowledgement retry, absolute frames, generation-only image decoding, missing publication neutrality and resource release on stop/restart. All eight session contracts observed failures before implementing validated publication loading, appearance-generation image caching, fresh nonce acknowledgement/retry and stopped-resource cleanup. Session package contracts pass. The native view now consumes that validated session, consent-filtered message and bounded pixels using host-driven preference refresh no faster than once a second; stop releases session and hosted content, and late frames stay inert. Actual preview/fullscreen process readback is still required before handoff integration.
- [-] Prepare app-side typed Sunrise RPC contracts separately from lockout enforcement. Verify bounded local payload, wire-precision echo, positive cancellation receipt and distinct availability/rejection/invalid-response outcomes before implementing the client. Native client contracts observed unavailable errors before implementing bounded ISO payloads, wire-precision echo checks and positive cancellation receipts. Default calls use the existing signature-pinned, deadline-bounded XPC transport; helper unavailability stays distinct from rejection. Existing enforcement behavior and signature pins are unchanged; corrected native GREEN and installed-helper acceptance remain required.
- [-] Prepare local-schedule Sunrise presentation resolution before app lifecycle integration. Contracts cover disabled defaults, days off, weekly search, stable absolute occurrence identity, normalized lead, scheduled unlock plus five-minute hold and shared wall-clock DST boundaries. Contracts observed missing occurrences and transition-day lock times shifted by an hour before implementing bounded weekly resolution and stable owner/absolute-window identity. Direct transition-day lock/unlock and elapsed-extension rollover regressions observed shifted clocks and an incorrect same-day unlock before correcting the shared schedule resolver. Lock/unlock clocks now use calendar wall-time matching; extensions add elapsed time, and unlock selects the next configured clock after the resolved lock. This corrects both Sunrise inputs and enforcement windows without a separate schedule calculation. No helper or power operation is added; corrected runtime GREEN remains required.
- [-] Bound companion pixel decoding before native host consumption. Real JPEG/PNG/HEIC fixtures must decode within the export limits; empty, corrupt, oversized, unsupported and over-dimension payloads must fail before image allocation. All three valid-format decoding contracts observed nil pixels after successful fixture encoding before implementing metadata-first, bounded, oriented ImageIO thumbnails. Rejection fixtures passed independently; corrected runtime GREEN remains required.
- [-] Prepare a private helper journal directory before composing live scheduling. Filesystem contracts cover owned 0700 creation, idempotent recovery, invalid namespace rejection, ancestor/base/leaf symlinks, writable directories, UID mismatch and non-directory collisions. Unsafe existing entries must remain untouched. Directory fixtures evaluate throwing filesystem reads before nonthrowing emptiness assertions. Actual private-creation and idempotence contracts observed unavailable errors before implementing descriptor-anchored traversal, root-or-required ancestor ownership, non-writable parents, private 0700 namespaces and inode-edge revalidation. Positive creation, idempotence and all unsafe-entry contracts pass using isolated 0700 fixtures under the canonical user home. Temporary ancestry observations are removed; the earlier temporary-path rejection is not assigned an unproven cause. Live helper path and physical wake acceptance remain required.
- [-] Prepare app-owned companion publication sequencing before lifecycle hooks. Injected contracts cover unchanged-snapshot deduplication, owned-image caching, changed choices, consent-safe export, write/read failures, and stale reads canceled by a newer appearance or disarming. Actual native contracts observed absent reads, writes, retries and stale-read entry before implementing generation-guarded publication. The app explicitly composes the module adapter outside demo/test hosts, reuses the display clock and requires fresh host acknowledgement; written preferences never claim process readback. Corrected native GREEN remains required.
- [-] Prepare Sunrise model lifecycle contracts before composing live effects. The optional observable runtime requires explicit injection; tests use private settings/license/ledger storage and fake display/helper operations. Cover configured schedules without enforcement, stronger restriction preservation, disabling cleanup, battery exclusion, distinct helper failures and disarmed demo/default runtimes. Actual native contracts observed missing plans, cleanup and status transitions before composing configured-schedule reconciliation. Live effects are created only at normal app launch; preference changes and the existing display clock reconcile them independently of enforcement. Corrected native GREEN and installed/physical acceptance remain required; no new observer or timer is started.
- [-] Prepare bounded owned rendition bytes for app-to-companion publication. Contracts require exact optimized bytes after original removal, and reject absent, corrupt, oversized, redirected and unowned files. All three imported-format cases observed nil bytes after successful import before adding owned-path validation, bounded regular-file reads and image header validation. Owned-byte runtime contracts pass; publication never uses an unrestricted file read.
- [-] Verify that returning to AC during the same Sunrise restores the original bounded display hold after battery exclusion, without repeating user activity. Both direct delivery and coordinator regressions observed an inactive display and missing reacquisition after AC returned. Activity remains deduplicated by occurrence, while the owned live token deduplicates continuously active holds; an eligible hold can resume after temporary battery exclusion. Corrected delivery and coordinator runtime contracts pass; sticky dismissal and idempotent teardown remain covered.
- [-] Require an actual Rest Screen settings status for Sunrise, separate from its opt-in controls. Native UI coverage checks the visible off state without enabling wake or launching system services; helper acceptance and display requests must not be described as monitor illumination. The actual native UI test observed the missing status label before adding the off state and separate scheduling, connection, rejection, battery and display-request messages. Corrected UI GREEN remains required; neither a helper receipt nor a display request claims monitor illumination.
- [-] Compose the daemon’s existing authenticated Sunrise operations with its tested fixed-owner scheduler, native adapter and root-owned private journal. Storage failure leaves optional wake scheduling unavailable while preserving enforcement. Installed-helper power behavior remains unverified. Composition references the adapter’s `SunrisePowerIO.liveFunctions` factory explicitly; hosted compilation and all injected app Sunrise/publication contracts pass. Installed and physical integration remain required.
- [-] Prepare companion occurrence selection from the configured local schedule, independently of wake opt-in and enforcement. Native contracts cover stable expiry, scheduled morning, neutral days off and stronger remote authority; actual native nil-date, missing morning and expiry failures preceded configured-schedule selection with stable expiry. Companion occurrence contracts pass; account authority is never an input.
- [-] Verify real app-to-companion process exchange with the opt-in `RestScreenSaverHostAcceptanceTests`. It uses the actual app publisher and module preferences, requires fresh acknowledgements for two palettes, restores only its four presentation keys, and never selects or starts a screensaver. Normal CI explicitly skips this allocated-session check; a skip is not acceptance.
- [ ] Verify the combined native experience, actual global accessibility, physical sleep/wake, authentication, multiple displays and app/companion artifacts before shipping acceptance.

Rollback removes optional feature integration and separate local appearance storage without changing synced settings, restriction policy or remote protocols. A returned API success cannot establish host loading, monitor illumination or physical acceptance.

## Continuous lockout and morning experience

Design: [lockout experience](lockout-experience-design.md). Execution: [implementation plan](internal/lockout-experience-plan.md). Source implementation and native acceptance are tracked separately. Completion requires the full native unit suite, rendered interaction and physical lifecycle checks to pass.

- [-] Retain per-display native hosts and shared reflection drafts across ordinary updates and monitor changes; ordinary ticks must not reorder visible windows during input. Native hold/focus acceptance remains required. Physical review scenes observe OS sleep/wake with a disarmed, elapsed-time demo clock and never reassert the real shield.
- [-] Keep active evening reflection content through midnight and suppress repeat prompts in the same scheduled night; native model regressions cover temporary release, delayed holds, original-night resolution and day-off handoff.
- [-] Compose schedule-anchored overnight/morning atmosphere and sequenced clock/content transitions; identify the borderless rest window and native hosting group for assistive technology, hide decorative sky layers, and finish rendered accessibility and interruption acceptance. Keep the unlock-time status opaque for reliable legibility and native contrast auditing. Hold confirmation must coexist with native button tracking while retaining its duration and authorization gates.
- [-] Resolve the current scene on wake with a per-display internal reveal cover and opaque black native backing for screen-covering rest windows; keep translucent warning windows separate. Interrupted wake cancels the previous reveal arm. System wake refreshes authority while waiting for a screen-wake notification before revealing; each attached display also waits for its own reported awake state, and newly connected displays begin covered. Native visibility callbacks reconcile static scenes without waiting for a clock tick. Native backing regressions exercise the actual window configuration; physical sleep/authentication and unequal-monitor wake remain acceptance gaps.
- [-] Horizon sky foundation: the model, CPU reference renderer and band drift live in `CurfewAtmosphere`; the Metal shader and `HorizonSkyView` live in `Curfew/UI/Horizon` and are compiled into the app and the screen saver. Today, the menu bar, the rest screen and the saver show the new scene; the mesh sky is removed. On-screen shader output, the saver in the system host, and the remaining screen redesigns are open.
- [-] Today and the menu bar follow the Horizon design: the countdown over the sky with "until curfew at (time)" or the warning line, the two hold-to-confirm actions just above the horizon, and the one thing on the ground with a circle to tick or "What is today for?" as a field. The greeting, scheduled unlock line, streak chip, status text and sky scrims are gone; where the sky behind the text falls short, a soft shade of the deeper sky sits behind the block at just the opacity needed (none where the sky already passes); its rendered coverage and the resulting contrast are tested over the whole day's palette. "15 more minutes" appears only while the engine offers an extension (the T-30 and T-15 stages). "Call it a day" records the stop and begins the lock through the durable deadline record a scheduled lock uses, so the helper, relaunches and the evening close-out treat it the same. The menu bar label is the drawn glyph; the popover carries the same countdown, one thing and actions. On Today one sky runs behind the system sidebar; Schedule and Journal keep the opaque sidebar. Real glass rendering, the sidebar's native contrast audit, keyboard and VoiceOver holds, and the lock arriving from Call it a day need review on a signed build.
- [x] Document the distinction between display wake, system wake and release authority. The approved [rest experience features](rest-experience-features.md) supersede the initial operating-limit proposal; native power integration and hardware acceptance remain tracked separately.
- [ ] Verify rendered motion, input, accessibility and physical sleep/wake journeys; retain a small composition boundary for future customization.

- [-] Expose the blocking rest/daybreak window presentation through native modal accessibility semantics while preserving nonmodal warning/timer windows. Cover the actual offscreen window getter for both rest configurations and for click-through warning/timer windows. Do not introduce application-modal event loops or alter retained multi-display lifecycle. Workspace navigation and the unchanged combined audit require independent native acceptance.

Dark rest scenes use Dark Aqua for their native window and inherited hosting-view appearance under either supplied application appearance, while warning/timer windows preserve the supplied appearance. Native appearance regressions cover both Aqua and Dark Aqua without changing application-wide appearance. Keep the actual contrast audit and interaction assertions unchanged; rendered light/dark native fit remains an acceptance requirement.

The evening and morning reflection intros use the same 18-point regular rounded typography and opaque warm white for legibility on a fullscreen reading surface. Copy, spacing and panels remain unchanged. The recorded 14-point evening native contrast failure is the failing baseline; the typography correction still requires rendered review and an actual native audit, independently of workspace and Touch Bar findings. Rollback restores only the evening intro font size; no enforcement, permissions or distribution behavior changes.

Remove the obsolete isolated unlock-label diagnostic and its special Debug workspace launch behavior while preserving the production unlock helpers and actual real-scene host path. Prior native evidence remains in private operational records; removing the control does not resolve the remaining audit findings or establish runtime acceptance. Rollback can restore the removed diagnostic slice without changing the shipping reflection labels.

Temporary observational tests capture editor readiness before each unchanged real-scene audit. They add no readiness wait/assertion and still support diagnosis of the remaining actual findings; remove them before final non-diagnostic acceptance.

Temporary audit callbacks log issue details and the directly associated element, then always return `false` to preserve every normal audit failure. They neither suppress issues nor change product or fixture behavior.

Temporary audit-only `continueAfterFailure` collection restores its prior value on every exit. It preserves failures and immediate-stop setup guards while attempting to collect night and morning findings in one run; it does not relax acceptance.

## Browser navigation ownership

- [x] Prevent delayed blocker work from replacing a newer work/authentication
      navigation, reviving a closed tab's request, or removing a newer request.
      Independent cloud RED observed six exact failures after a 46-test passing
      baseline. The original 54-test expanded suite remains frozen.
- [x] Close the fresh review's stale policy-delivery finding with three separate
      synthetic cases, preserving the original tests and dependency lock.
      Parent cloud verified the initial fix at 54/54, then observed the three
      exact review failures out of 57 with typecheck passing. The generation
      guard then passed the same 57 tests and typecheck in the preserved cloud
      tree, with no skips, test/lock changes or reinstall. Installed-browser
      acceptance remains pending.
- [ ] Complete normal formatting/hooks and actual packaged Chrome acceptance
      before release. Production extension identity remains unresolved; this
      change does not ship or enable browser enforcement.

## Paid launch readiness — 2026-10-29

- [x] Handle signed, paid asynchronous checkout success with the existing SKU
      and expected-mode guards. Preserve renewed licenses and canceled tokens
      when the same checkout arrives under a different event ID.
- [x] Add issuer regressions for delayed payment delivery, distinct-event
      renewal/cancellation replay and failed renewal preserving the paid expiry.
- [-] Complete the consolidated paid-launch checklist in `plus-activation.md`.
  Live download 0.0.16, issuer modes/public signers, retained payment prices,
  inactive links and webhook subscriptions were inspected. Existing Test-mode
  authorization, sandbox purchase/license/download/activation and refund
  acceptance, transactional ledger cutover, signed-app acceptance and billing
  activation remain open. Production payment verification is read-only; no
  production test charge or real purchase is an acceptance requirement.

- [x] Require an atomic D1 authority for concurrent delivery and all key reads;
      retain KV for a reviewed private import, fail closed until readiness is
      accepted, and deliver restore mail through a durable leased outbox.
- [x] Reconcile confirmed full refunds across activation, restore, refresh and
      legacy GET delivery. Require actual funded invoice periods; preserve
      cancellation and non-refunded history. Review found partial-invoice replay
      and legacy allocation fallback; both regressions failed first and pass.
- [x] Install the reviewed issuer dependencies in the macOS package-check job
      before its SQL formatter regression; keep the frozen lock and test intact.
      Keep capture signing checks strict while accepting canonical YAML quoting.
- [x] Prepare an offline signer-verified, environment-bound private import with
      no automatic readiness switch, remote mutation or resource provisioning.

## Lockout bypass hardening

- [x] Ignore enforcement-owner records without a recognized Curfew identity.
- [x] Own keyboard focus during enforced lockout: activate, kiosk presentation,
      reclaim on resign/hide, unhidable windows, immediate display coverage.
- [x] Clamp a restored override to the recorded grant plus configured duration.
- [x] Refuse uninstall and rest-screen Settings routes while curfew holds.
- [x] Veto quit during lockout except logout, restart, and shutdown; no
      supervisor back-off while a lockout deadline runs.
- [x] Warn before an override that runs past the lock time expires.
- [ ] Verify focus, kiosk options, hide, display attach, and quit veto in a real
      signed lockout on an isolated Mac; unit tests inject every AppKit effect.

## Background recovery after clock corrections

- [x] Keep only the remaining restart backoff when the wall clock moves backward,
      preserving in-flight launch coalescing and the existing crash-loop limit.
      Regression tests failed before the fix. This does not change schedules,
      permissions, stored deadlines, or installed services.
- [ ] Accept the fix in the next signed candidate on an isolated Mac with a real
      clock correction and process restart; the published 0.0.16 installer does
      not contain this source change. Rollback restores the previous supervisor
      policy without deleting user state. See the existing background supervisor
      gate in `Documentation/RELEASE.md`.

## Worktree preparation

- [x] Keep root command shortcuts separate from the independent frontend and
      backend pnpm workspaces. Resolve frozen dependency locks through the pinned
      setup command without a conflicting ancestor workspace.

## Formatting toolchain

- [x] Use one reviewed SwiftFormat release for native commands, CI, and commit
      formatting while preserving `.swiftformat` as the style authority.
- [x] Keep the landing site's shared Astro preset and staged formatter on the
      same exact parser release. Regenerate the formatter cache integrity lock
      with that dependency change while preserving native tool pins.

## Formatting on commit

- [x] Prepare the pinned formatter tools during repository setup and install the
      managed commit hooks without replacing the existing commit-message wrapping.
- [x] Format the source and configuration content selected for a commit while
      retaining unstaged edits, file modes, and unrelated index entries. A missing
      tool or formatting failure must stop the commit without partially updating it.
- [x] Keep generated deployment files and package-manager output under their
      existing generators rather than formatting those files independently.

## Studio app namespace

- [x] Move signed app, widget, and test bundle identities beneath
      `studio.hypertext.apps.curfew`, with isolated development variants and exact
      helper-client trust for the new app IDs.
- [x] Use the canonical flavor identity for ownership when bundle metadata is
      absent, with matching acquisition and release defaults. Keep historical
      ownership records and retained storage identities compatible.
- [x] Preserve existing settings, licenses, account-key services, canonical
      filesystem storage. Migrate the development helper registration after
      authenticated removal, and recognize old and new ownership records without
      allowing one flavor to impersonate another.
- [x] Use the Studio-owned production widget snapshot group
      `group.studio.hypertext.apps.curfew`; retain development flavor groups and the
      historical legacy-group activity migration source. Regenerate widget snapshots
      from canonical settings instead of relocating user databases.
- [ ] Issue matching Studio production profiles and verify a signed install,
      retained data/key access, helper registration, widgets and update behavior.

## Copy, permissions, and Settings

- [x] Explain the macOS Device Control and Data Access label, administrator
      authentication, and background-service checks in setup, troubleshooting, and
      privacy help.
      The MacBook walkthrough on November 3, 2026 verified these prompts and the
      resulting Protection states. Other macOS versions and signed-release setup
      still need their own acceptance. The in-app repair message names both macOS
      labels. Account help distinguishes sign-in recovery codes from the encryption
      Recovery Key. Roll back the help and app copy together. No permission or
      enforcement behavior changed.

- [x] Replace the tall Settings page with nine categories. Keep upstream Protection for permission health, background protection, and setup. Keep allowances and warning times on Lockout. Retain native grouped forms and arrow-key sidebar navigation. See `settings-ui.md`.
- [x] Share the documented Curfew Xcode scheme with app, unit-test, and UI-test targets to keep the native commands independent of Xcode automatic scheme generation and local suppression settings. The missing-scheme build and contract test failed before the shared configuration was added.
- [x] Compare extension icon rasters within the documented SDK tolerance while retaining dimensions, transparency, and safe-margin checks. Preserve the committed artwork.
- [x] Keep the setup action in Protection’s fixed heading so permission and helper guidance cannot push it below a 760×520 window. The two minimum-window UI regressions failed before the layout fix.
- [x] Retain aligned values, paired counts and durations, trailing switches, separate camera/reminder sections, and visible consent summaries. Preserve upstream account recovery, enrollment gates, and review fixtures. Include the upstream five-minute override wait in shared instructions.

The October 23, 2026 rebase resolved ten restore conflicts, then incorporated the upstream architecture fix at `330744e` without further conflicts. It preserves upstream app identities, signing configuration, setup routing, and the pinned formatter. Protection remains the permission/setup destination. All 1,094 macOS unit tests, 134 package tests, 187 repository checks, formatting, strict lint, and 69 extension tests pass. Extension typechecking and the production-mode build with a test identity pass. Local website validation cannot install the private Studio packages: the existing GitHub token lacks package access, and the offline retry also fails. The unsigned Debug build passes, and live fixture checks cover all nine Settings pages, arrow keys, and accessible stepper values. Xcode’s generated UI runner initially had an invalid resource signature. After repairing that test artifact with an ad-hoc signature, all five focused Settings UI tests pass, including both minimum-window regressions. Signed permission acceptance and spoken VoiceOver remain separate release gates.

## Update retry and first-run instructions

- [x] Route every homepage Mac download link through the installer-availability
      page, including the closing footer invitation.
- [x] Observe Sparkle availability throughout an update check so the command
      becomes available again after a failure or cancellation, and reject duplicate
      requests while a check is in progress.
- [x] Explain seven-day schedule consent and the remote-controls-only choice in
      installation help; use the current Warnings and Limits settings destinations.
- [x] Route the homepage download entry through the download page and describe
      installer availability honestly until the first public Mac release exists.
- [x] Give the app's Plus link a visible availability destination on the homepage.
- [ ] Verify update failure and retry in the signed release candidate, alongside
      first-run schedule consent and a successful signed update on an isolated Mac.

## Purchase restoration entry

- [x] Start a new restoration form without errors from an earlier manual-key
      activation. Keep existing licenses intact and invalidate earlier operations.
- [x] Explain app activation, inbox restoration, manual-key fallback, and offline
      license verification in purchase help, with current product support contact.

## Native wake-failure regression timing

- [-] Await override clearing and offline reporting independently of the
  inverted healthy-state expectation. Preserve partial-poll failure coverage
  under hosted runner load and join pending operations before fixture teardown.
  Production behavior is unchanged; full native-suite validation is required.

## Native reconnect regression timing

- [x] Run native quality checks and graphical acceptance on hosted ARM64
      macOS 26, matching the signed-candidate lane. Avoid Intel test-host preparation
      failures and IconServices crashes during accessibility snapshots; retain
      every native and UI assertion. Keep DerivedData caches separate by runner
      architecture. Signing and release architecture selection remain unchanged.
      Reverting the runner labels restores the prior lanes without a product or
      data migration, but
      requires revalidation of system accessibility before relying on its results.
- [ ] Confirm the full app-host and graphical suites complete on their images;
      local compilation and headless targeted tests do not replace these checks.
- [x] Run each website policy-navigation viewport as an independent browser
      case. Preserve desktop, mobile, keyboard, policy-history and three-browser
      coverage without accumulating three journeys under one test timeout.

- [x] Bind every browser completion to the sign-in attempt that opened it so
      delayed cancellation cannot close a replacement sign-in. Keep existing
      enrollment and credentials untouched when an old completion is ignored.
- [x] Verify override removal and partial-poll health by awaiting a completed
      reconciliation instead of requiring network callbacks within 200 ms. Keep
      independent polling coverage for a wake request that never returns.
- [x] Record native sign-in presentation, browser-start, and browser-completion
      failures in the existing OAuth diagnostic category. Include only the error
      domain and numeric code, never the sign-in URL, credentials, or response body.
      This changes diagnostics only; reconnect, consent, and enforcement rules stay
      unchanged. Reverting these logs does not require a data migration.

- [x] Wait for the new polling session's health event independently of the
      inverted old-session failure expectation. Preserve the reconnect isolation
      assertion under hosted runner load without treating a 200 ms wait as a
      transport latency requirement. Production transport and installed behavior
      are unchanged; verify the full native suite before release.

## Production publication

- [-] Publish the public marketing frontend through native Astro and Worker
  commands independently of Apple/native release readiness. Preserve account
  entry, service routes, documentation, downloads and genuine update-feed bytes;
  accept the actual public site after separately approved cutover.
- [x] Remove the standalone Pages-only website publication workflow and its
      custom preparation/verification wrapper. Use native deployment history and
      retain recorded native versions and routing baselines for explicit recovery.
- [x] Remove website-only domain and provider-inventory wrappers. Keep production
      Cloudflare credentials out of PR validation and use native operator commands
      for approved domain administration.
- [x] Install approved Developer ID app/widget provisioning profiles for signed
      candidates, bind archive/export to their UUIDs, and remove job-owned files.
- [ ] Resolve Apple identifier ownership and supply the issued production
      profiles; verify archive, signing, notarization, and native acceptance.
- [x] Retain the browser-validated static website with a content/configuration
      identity; reject obsolete Pages runtime files.
- [x] Provide manual activation of matching signed candidate and website bytes,
      with fresh private owner acceptance, website TLS, prepared services,
      immutable release assets, and live feed/redirect/retirement checks.
- [x] Keep publication workflow tests hermetic on clean runners: intercept the
      workflow's GitHub CLI and hosting commands in the test shell without
      depending on executable temporary files or ambient credentials. This
      changes test execution only; production activation commands are unchanged.
- [ ] Complete production provider, device, assistant, billing, licensing, mail,
      and update acceptance; publish the approved artifacts and verify the cutover.

## Signed emergency-release timestamp persistence

- [x] Sign emergency releases using the timestamp precision stored in their existing
      JSON record, so a release remains verifiable after saving and loading at a second
      boundary. Preserve the signing contract, record format and grant expiry bound.
- [x] Cover deterministic boundary timestamps and validate the native checks before
      integrating the website and documentation changes.

## Website domain preparation

- [x] Activate the public website on the new main domain and permanently redirect
      public old-domain paths and queries, retaining existing account access and
      native update-feed state independently of the signed app release.

- [x] Document Worker hostname setup through the shared hosting configuration and
      native deployment and explicit route/DNS reversal for approved recovery.
      Preserve native/backend release requirements.
- [x] Attach and activate the new hostname with verified DNS and TLS before the
      coordinated production cutover; retain the existing public hostname for its
      permanent redirect.

## License deployment configuration

- [x] Require a verified shared deployment artifact for license cf builds,
      retain the existing Worker/account/KV identities, and expose configuration
      provenance on health responses without changing the health payload.
- [x] Validate license Worker behavior, types, artifact identity, and the same
      cf build/prebuilt dry-run in CI before deployment.
- [x] Isolate license test configuration and discovery when CI checks out the
      app beneath the backend repository; never inherit the enclosing test runner.
- [ ] Disable the independent license Git build before coordinated activation;
      deploy the approved artifact with retained signing secrets and verify its
      health identity, licensing, and Stripe delivery on the new hostname.

## Public legal policies

- [x] Standardize operator, official contact, eligibility, authorized content use,
      adult purchases with organization authority where relevant, consumer rights,
      and source-backed privacy/retention disclosures including local MCP activity
      and device-attributed summaries. Current public contact links distinguish
      product help and general inquiries from official Studio legal/privacy notices.
      Retention describes scheduled batch cleanup without assuming a cron interval.
      Preserve previous policies in native `/legal/history` routes and retain HTML
      aliases. Terms changes use a 30-day existing-user notice; lifetime/MIT/refund
      rights remain intact.
- [ ] Publish policies and deliver the material-change notice through account
      communications before relying on revised Terms for existing users. Verify
      the legal mailbox and deployed routes separately from local site checks.

## Connect a Mac over SSH (2026-12-08)

- [x] Let a Mac reachable only over SSH join an account with
      `Curfew --ssh-enroll`. A dedicated entry point routes the flag to a
      terminal enrollment that prints the sign-in URL, accepts the pasted
      `Open Curfew` callback, and walks registration, recovery-key save or
      entry, and reauthorization through the same `AccountEnrollmentController`
      the Settings page uses. A per-user process lock (`.account-oauth.lock`
      and the enrollment transaction lock) keeps the app and a terminal
      enrollment from writing the same enrollment at once; the lock refuses
      symlinks, foreign-owned and world-writable directories, and releases on
      crash. Sign-in without a window fails before offering a URL unless the
      caller opted into headless sign-in. No wire format, entitlement or
      account data shape changed.
- [x] Let the running app adopt a finished SSH enrollment. The terminal
      enrollment leaves a Keychain marker and posts a distributed
      notification; the app checks the marker on that notification and on
      every activation. It adopts only a marker that names this Mac's own ready
      enrollment and discards any other, so a forged marker or notification
      cannot swap in a different identity. A marker never replaces an
      enrollment the app already uses, and the app consumes it once both agree.
- [ ] Prove one signed-build SSH enrollment on a display-less Mac reaches the
      account and reports online. Rollback is the prior signed app; the flag
      is inert there.

## Cross-browser account callback (2026-10-13)

- [x] Accept a user-clicked `account-oauth/callback` continuation using the
      already registered, environment-specific scheme only for an exact pending
      state. Convert it to the claimed HTTPS callback before the existing native
      exchange; leave the PKCE verifier in memory and Docket routing separate.
      Headless CurfewKit tests cover malformed and cross-environment URLs; an
      app-host regression covers pending-state consumption and Docket isolation.
      No wire format, entitlement, account data, or app version changed.
- [ ] Run the app-host regression on hosted CI, install a signed update, and
      prove one cross-browser Studio Dev sign-in reaches the same enrolled Mac and
      reports online through the staging connector. Local headless tests/builds
      cannot establish that live callback. Rollback is the prior signed app; do
      not erase the enrollment or repeat authenticator/recovery setup.

## Native reconnect after browser sign-in (2026-10-13)

- [-] Keep a rejected account credential terminal until same-account
  reauthentication succeeds. A rejected transport must stop publishing status
  and ignore stale callbacks; ordinary settings or license reconciliation
  must not restart it. Preserve pending encrypted changes across the explicit
  reconnect. Reject invalid wake updates and failed local release writes
  without terminating otherwise valid credentials. This prevents a completed
  browser sign-in from appearing to reconnect a Mac while its status channel
  remains stopped, without turning local update errors into sign-in loops.
- [-] Keep coordinator access denial terminal until the owner reviews this
  Mac’s access and explicitly retries its saved enrollment. Settings offers
  that retry without opening sign-in or registering a new device; the
  coordinator must still authorize it. Confirm the installed app’s recovery
  path before marking this complete. No credential or wire format changes.
- [-] Retry an unavailable or stale privileged-helper status channel from the
  display clock, at most once per 30 seconds and only while the registered
  helper is enabled. The read-only check must not arm enforcement, prompt for
  approval, run during maintenance, or make the one-second UI clock block.
  This lets a transient helper interruption recover without opening Settings.
- [ ] Prove the signed installed Studio Dev app completes one same-account
      reconnect and publishes fresh online status to the authenticated staging
      connector. Do not repeat authenticator or recovery setup, erase enrollment,
      or issue a lock/unlock during this check. Rollback is the prior signed Dev
      app; preserve stored credentials, device keys, and lockout state.

## Safe release candidate boundary

- [-] Separate candidate preparation from production activation without domain
  or purchase-service changes. Exact 0.0.13 consumers, Studio signing, independent
  existing-source configuration snapshot, four embedded executable checks,
  prearchive public-key pairing and public-retention admission are covered by
  failing-first policy tests. This source split excludes issuer/site/public-docs
  and Cloudflare production configuration. Real signed-device/provider evidence,
  public-exposure approval and activation remain open. See `RELEASE.md` and
  `release-evidence/v0.0.1.md`. Withhold activation or withdraw the first release;
  never replace an active helper or overwrite enforcement state as rollback.
  Adversarial review added fail-closed cleanup of job-owned signing material
  before an immutable artifact action. A synthetic-file regression failed first
  for missing cleanup, then verified actual removal and Keychain-failure handling.
  Keep the Developer ID certificate import after unsigned quality checks and
  before archive, so test dependencies cannot access the signing keychain.

## Daybreak test-window lifecycle (2026-10-13)

- [x] Match the production daybreak-window cleanup in the native regressions.
      Two hosted parallel test attempts ended in a SIGSEGV and left hundreds of
      tests unrun. A diagnostic serial attempt completed 1,004 of 1,006 tests and
      isolated both failures to the new daybreak window tests; its crash report
      faults in `objc_release` while the test host drains an autorelease pool.
      Those tests called `close()` on their windows, unlike production, which uses
      `orderOut(nil)` and releases its strong references. The tests now use that
      same lifecycle. The temporary serial CI setting was removed because it did
      not resolve the crash. This is test-only: installed behavior, signing,
      permissions, and remote-command handling do not change. Hosted full-suite
      and UI-capture CI must pass before release acceptance.

- [x] Make the override-vs-wake cadence regression event-driven. After the
      daybreak tests passed, hosted CI 38469181460 completed 1,005 of 1,006 native
      tests; the lone failure was a 150 ms wall-clock expectation under runner
      load. The test now waits for the wake request to begin, holds its response
      pending, and counts two override polls that occur afterward. Its five-second
      expectation is only a deadlock guard, not a cadence or latency requirement;
      the production transport and its 20 ms fixture interval are unchanged.

- [x] Keep the override-failure health regression event-bound under parallel
      test-host scheduling. The account-poll and offline callbacks must both occur,
      and a healthy callback must remain absent throughout the bounded wait. The
      wait is a test deadlock guard, not a product latency target; transport behavior
      and release configuration are unchanged.

## Renewed account connection handoff (2026-10-12)

- [-] Keep a failed local eligibility-snapshot write separate from lost account
  credentials. A full or temporarily read-only disk must leave the saved
  enrollment and OAuth session intact, report the status channel offline, and
  retry on a later heartbeat after storage recovers. A genuinely missing
  enrollment, malformed or oversized JSON, or an unsafe file entry still
  requires device-identity repair, without offering a sign-in action that
  cannot work without that same record. Settings instead gives a direct support
  contact while leaving the local schedule intact. The coordinator must never
  receive a report whose matching local command-eligibility snapshot was not
  saved.
  Verify the signed installed app resumes status publication after recovery;
  no remote lock or unlock is needed. Rollback keeps the existing enrollment
  but restores the prior false sign-in-required behavior on local write errors.

- [x] Keep revoked refresh credentials distinct from temporary offline status.
      The native transport regression waits for the terminal sign-in-required
      callback before checking that no offline callback follows; its bounded wait
      is a deadlock guard, not an OAuth latency requirement. This changes only test
      synchronization, not credential handling or installed-app behavior.

- [x] Resume the native transport after successful same-account reauthentication.
      The previous flow persisted credentials but left the rejected transport stopped
      and the engine active, so another ordinary start was ignored. Reauthentication
      now returns explicit success; Connections checks the enrollment is unchanged
      and drains/restarts transport. Cancellation and failure do not restart it.
      Pending encrypted changes survive; maintenance and intervening lifecycle
      changes prevent a stale restart. The actual engine regression failed first
      with one connection instead of two and a still-rejected status, then passed
      in the existing background harness. At 06:13:31Z the signed installed update
      reports online with fresh disarmed status through the actual Codex connector.
      A second interactive reauthentication is not claimed. No wire, version,
      enrollment, permission, or enforcement change is introduced. Rollback is the
      prior signed app with stored credentials and all device state preserved.
      CI also exposed two enforcement fixtures that never enabled enforcement and
      an overlong helper explanation; the fixtures now explicitly enable their
      isolated models, and the permission explanation uses the existing footer.
      The authorization prompt key now has explicit C-string lifetime through the
      system call, resolving a compiler pointer-lifetime warning without adding
      rights or another prompt.

## CI action version assertions (2026-10-12)

- [x] Accept numeric major, minor, and patch action tags in the unit-test
      diagnostics assertion. The pinned `actions/upload-artifact@v7.0.2` remains;
      failure-only upload, artifact name, and result-bundle path are still required.
      Focused Node script tests verify this correction; native build/lint checks are
      outside this fix's authorized validation scope. No app behavior changes.
      Rollback is the assertion change alone; action upgrades need not be reverted.

## Idle account-sync write budget (2026-10-12)

- [-] Replace idle protected HTTP polling with the existing authenticated socket.
  Separate liveness from semantic status, suppress only acknowledged or already
  in-flight identical reports, retry failed reports, and preserve the daemon's
  exact-version eligibility fence. A main-actor publication ledger has seven
  headless regressions and is connected to native publication. CI observed the
  transport regression before implementation: unchanged heartbeat18 replaced
  eligible version17; that regression now passes on CI 38302226143. That run also
  exposed a stale fixture: its supposed changed report changed only metadata.
  The fixture now changes phase and preserves its late-response assertions.
  The socket consumer, monotonic scheduler and independent channels are wired.
  Headless regressions cover an actual suspended connection boundary, handshake
  timeout until first pong, receive-loop hints/revocation, late-open cleanup,
  bounded reconnect jitter, coalescing and a full-day idle read budget (2,304
  protected reads versus 23,040 previously; this is not a live indexed-write count).
  Review found a delayed socket-refresh rejection can stop a replacement session;
  CI 38304524293 reproduced generation2 instead of1, then its generation fence
  was restored. Terminal rejection now intentionally reports once and stops all
  channels instead of producing duplicate failures. A wake/network observer now
  reconnects without UI, and headless RED/GREEN regressions cover immediate
  restoration and closing a dropped socket consumer. CI 38305592933 passed the
  stale socket-refresh fence and reproduced the new status POST refresh regression.
  Status publication now shares the single-refresh retry path. Teardown cancels
  owned refresh tasks and fences late credential writes; restored sockets retain
  their backoff history, with observed headless RED/GREEN coverage. Final native
  CI must verify these fixes before installation.
  Final review identified command/result ordering lost by independent tasks;
  CI 38308503697 cleanly reproduced forbidden command fetching after a failed
  result POST. Commands now await the same owned result-publication task as the
  result channel; unrelated channels remain independent. Cleanup precedes task
  completion so refreshed retries cannot rejoin cached failed work.
  CI 38307160113 exposed fixture teardown traffic and failed status refresh/cadence;
  CI 38308319780/38308503697 reproduced one stale operation instead of zero.
  - [x] Allow the hosted ordering test three seconds for its simulated result
        callback under scheduler load while retaining the exact expired-result,
        fresh-result, then command-fetch assertion. This adjusts test timing only;
        native result publication and device behavior are unchanged.
        The pre-operation generation/cancellation guard and fixture cancellation are
        fixed; full native CI is still required. No runtime timeout budgets were increased.
        CI 38309791533 exposed duplicate successful result uploads while the daemon
        awaits receipt verification. Connection-local acknowledged-result deduplication
        now preserves retryability and clears on reconnect. Authorized HTTP checks
        cancellation across challenge suspension; cadence fixtures await session
        invalidation before releasing handlers. Final hosted verification remains open.
        CI 38310819506 reproduced suppressed replacement delivery after receipt removal;
        suppression now requires the exact still-present candidate and never represents
        daemon acceptance. Protocol fixtures snapshot request handlers at construction
        as invalidation alone did not prevent a delayed startLoading handler race.
        CI 38311757940 passed those regressions and exposed the equivalent deferred
        handler race in the general transport fixture; its snapshot is now aligned.
        CI 38312352269 still failed both missing-handler cases, so snapshots alone
        were insufficient. CI 38313551603 traces now prove Foundation constructed
        cadence requests after session invalidation; cadence mock behavior is bound
        per session, with canceled tombstones instead of a next-test global lookup.
        CI 38314500184 passed all cadence cases but found the same cleared-handler
        defect in the general fixture. Both fixtures now bind per-session behavior;
        the reconnect regression explicitly replaces its own active mock behavior.
        Hosted green verification remains outstanding. Async fixture teardown cancels
        and joins currently owned operations, with a suspended-operation regression and request/session
        lifecycle diagnostics. The intentional reconnect race keeps immediate
        disconnect. Hosted GREEN remains open; normal
        interactive disconnect is unchanged.
        Native integration verification is still in progress;
        app-hosted tests are not run on this Mac because they can steal focus.
        Keep a 60-second independent command fallback inside the five-minute delivery
        TTL, coalesced event reconciliation and slower peer/wake polling. Failed sends,
        cancellation and reconnect cannot be mistaken for acknowledged synchronization.
        No wire/schema/version change. Do not ship deduplication without socket liveness:
        it would otherwise make an unchanged Mac appear offline. Installed acceptance
        and a measured indexed-write budget remain open. Rollback is the previous app
        build with enrollment preserved; no new remote lock is authorized.

Source: [`Documentation/plan.md`](./plan.md)
Test Matrix: [`Documentation/todo-test-matrix.md`](./todo-test-matrix.md)
Owner: Willie + Claude
Status legend: `[ ]` todo, `[-]` in progress, `[x]` done

> **v0.1 launch status (2026-08-01):** Core enforcement, flexible schedules,
> CLI, user-approved MCP requests, user-confirmed reflections, CI/release
> scaffolding, and the landing site are implemented. Release builds enable the
> local MCP integration and packaged privileged helper; CloudKit, Calendar, and
> WidgetKit remain disabled pending production Apple provisioning and signed-artifact
> validation. The helper still requires the signed install/reboot/uninstall checks
> in `Documentation/RELEASE.md`. The production license issuer is deployed and its envelope-v2
> health endpoint is live, but the landing sale gate remains closed: no
> production checkout-to-license delivery has been proven from a signed app
> release. Items below marked `[ ]` are external release gates or v0.2+ targets
> unless noted otherwise.

> **MCP guide compatibility:** Mintlify reserves `/mcp`. Keep the source page
> `mcp-guide` and the exact proxy alias from `/docs/mcp` to `/docs/mcp-guide`,
> including query strings. Accept the published source and complete proxy
> behavior before replacing the existing public guide.

> **Marketing capture safety:** `scripts/capture-marketing.sh` launches and
> captures only its own fixture process. It never kills an existing Curfew
> process or substitutes a full-screen desktop capture when no fixture window
> is found.

---

## Background enforcement

- [x] Keep Curfew enforcing with every ordinary window closed. The user-session supervisor restarts the app after termination, while the app retains schedule and overlay ownership. Signed staging verified Quit, Force Quit, lockout with zero ordinary windows, reused launches, deliberate foreground reopen, and unregister cleanup on October 4, 2026. Login, wake, approval/revocation, and keyboard-shield acceptance remain release gates below.
- [x] Persist local extension, snooze, override expiry, weekly uses, and reset boundaries before applying grants. Preserve spent uses when weekly limits change. Corrupt state denies new local grants and surfaces a storage error.
- [x] Preserve current main's company-team Debug App Group and separate development storage. WidgetKit remains disabled in development. The October 4 entitlement removal applied to the older development identity and is not part of this integration.
- [x] Add explicit keyboard-shield acceptance to signed staging fixtures. Only Debug compiled with `CURFEW_STAGING` honors `CurfewAcceptanceKeyboardShield`; ordinary captures and test hosts remain disarmed. Shutdown and shared enforcement ownership remain disabled in the fixture.
- [ ] Pass the signed supervisor acceptance gate in [RELEASE.md](RELEASE.md): registration, approval, Quit, Force Quit, login, wake, concurrent launch, degraded permissions, and unregister cleanup. See [background-enforcement.md](background-enforcement.md) for the recovery gap and rollback.

## 0. Foundation and Project Structure

- [-] Adopt the Studio Mintlify configuration, setup, and authoring standard while retaining Mintlify and product branding. Use the accessible docs primary orange `#b25e30` and preserve the approved light/dark themes. Publish reviewed `main/web/docs` source through the existing Git connection and retain `/docs/mcp` through the nonreserved `mcp-guide` alias. Use shared packages and frozen registry locks with repository Actions Read access. Accept navigation, anchors, assets, search and discovery on the protected marketing Worker preview before production cutover. See `Documentation/website.md`.

- [x] Bundle the pinned Chrome native messaging host with signed browser queues, atomic policy snapshots, stale-review rejection, heartbeat health, and uninstall cleanup. See [browser native host](browser-native-host.md). The keyless first-upload artifact is reproducible; creating the Web Store item and pinning its assigned `CURFEW_BROWSER_EXTENSION_ID` remain release work.
- [x] Isolate development and production Chrome host names, reject unsafe helper executables, bound complete signed queue records, and revoke active hosts before uninstall deletes their state.

- [x] Create `CurfewKit` SPM library for shared domain models (CurfewKit/Sources/CurfewKit/). App/widget/CLI/MCP all link it as a library product and depend on it via public types (`import CurfewKit`).
- [x] Convert app shell to a standard macOS app window (`LSUIElement = false`) with menu bar quick access.
- [x] Default debug/Xcode launch starts with enforcement disarmed unless explicitly enabled.
- [x] Add a dedicated app launch coordinator so app startup orchestration is isolated from scene composition.
- [x] Add targets for `curfew-mcp`, `curfew-ctl`, `curfew-daemon`, and the WidgetKit extension.
- [x] Keep synchronized app/Widget groups normalized, exclude target-owned `Info.plist` files from resources, and verify the package-backed Widget through its generated scheme.
- [x] Define the v0.1 Release entitlements: Apple Events and App Group present; iCloud, APS, and user-selected-file access intentionally absent. Exact signed-artifact validation remains a release gate, not an implementation TODO.
- [x] Define centralized app constants (`AppGroup`, bundle IDs, CloudKit record names via SharedPaths.swift).
- [x] Add feature flags with safe defaults off and an explicit `shippingV1` preset: WidgetKit/MCP/helper on, CloudKit/Calendar off.

## 1. Schedule + Enforcement Core

- [x] Implement weekly schedule model (per-day end time, unlock time, day-off support). The Settings/onboarding copy now frames these as "Work ends" and "Work resumes" so the editable times line up with the actual enforcement window.
- [x] Propose 22:00–06:00 on weekdays for a new install without rewriting saved schedules. Edits apply immediately while automatic scheduling is off; automatic lockouts require an explicit weekly-schedule choice before setup finishes.
- [x] Keep previously completed Curfew Dev installs, including retained Studio Dev installations, remote-only until they explicitly enable their saved weekly schedule. A missing consent record must not arm the proposed 22:00 schedule in development, and a signed development app identity must not inherit production schedule behavior from the launch environment; production retains its existing compatibility default, and a saved choice remains authoritative. Show all seven effective rules and require separate confirmation if arming may lock now or within a minute; preserve active durable deadlines and authorized fixed-duration remote locks. App Intents, the local schedule tool, and the CLI must report observed enforcement and the inactive automatic schedule accurately.
- [x] When a completed development install lacks a schedule choice, persist the protective remote-only value before startup evaluation so a rollback after that launch cannot silently rearm its saved weekly times. Preserve the distinction between migration and an explicit user choice in Settings; do not change production's compatibility default or an existing opt-in. Do not roll back an affected development install before this migration has run.
- [x] Keep app-host test fixtures honest about weekly-schedule consent: scheduled-enforcement scenarios opt in explicitly, while migration and remote-only command/status coverage leave consent absent. Status reporting must publish the inactive schedule and an unknown phase when enforcement is off, even when saved rules are lock-capable. This preserves safety coverage without changing the installed app or remote-command behavior.
- [x] Make onboarding's reviewed-weekly-schedule selection one state transition so the choice reliably enables Next after viewing the saved rules; the remote-only choice remains available.
- [x] Keep all seven effective rules and both automatic-schedule choices visible and clickable in the minimum first-run window; show the selected choice before Next advances.
- [x] Implement schedule presets: 9-to-5, Startup Hours, Half Day.
- [x] Enforce anti-bypass policy — stricter changes apply next day; weaker require 24-hour cooldown.
- [x] Make raised weekly limits wait like a looser schedule. Raising the count or length of more time or overrides is queued as a `PendingLimitChange` timed by `SchedulePolicyEngine.earliestEffectiveDate(for: .weaker)` and held while this Mac is locked; lowering applies at once and clears a waiting raise; asking for the value in force cancels it. The limit fields in `CurfewSettings` always hold the value in force, so every reader stays on it until the raise applies. Raises synced from another Mac are re-timed by this Mac's clock. Older saved settings load with nothing waiting. Settings > Warnings and limits shows the value in force, the waiting raise under the row's label and a Keep button beside the stepper. Rollback: an older build ignores `pendingLimitChanges` and keeps the value in force.
- [ ] Decide whether moving "Week starts on" should wait too: today it applies at once, so moving the refill day to tomorrow refills more time and overrides a few days early.
- [x] Defend schedule and limit cooldowns against a clock set forward while unlocked. Every tick compares the wall clock with time since boot, which counts through sleep and ignores clock changes. When the two differ by more than a minute, every waiting schedule and limit change moves by the difference, so each keeps the same real time to wait. The latest reading is saved hourly, so a relaunch in the same boot still notices a clock moved while Curfew was closed.
- [ ] Notice a clock moved while Curfew is closed and the Mac then restarts. Time since boot restarts with the Mac, so the saved reading cannot be compared.
- [ ] Keep the weekly refill from running early when the clock is set past the refill day.
- [x] Add DST-safe local timezone handling and schedule resolution tests.
- [x] Add schedule summary sentence generation for Settings.
- [x] Add a single `EnforcementSnapshot` read model for UI surfaces.
- [x] Add "Apply to all days" action in schedule editor.

## 2. Warning Escalation

- [x] Implement warning stage engine for `T-30`, `T-15`, `T-5`, `T-2`, `T-1`, `T-0`.
- [x] Deliver warnings via `UNUserNotificationCenter` with categories/actions.
- [x] Add snooze (1 minute) action only for `T-30` and `T-15`.
- [x] Build click-through dim overlay windows with stage-specific opacity.
- [x] Add always-on-top floating timer for last 5 minutes.
- [x] Add advanced settings to customize warning intervals.
- [x] Keep warning cues visible over fullscreen apps. Show a dismissible notice at T-30 and T-15, then a persistent, named countdown with dimming in the final five minutes. The next warning stage re-arms the notice. The T-0 lockout screen replaces the notification banner.
- [x] Polish the warning notice (December 5, 2026). The countdown now says what it counts to ("15:02 until curfew at 10:30 PM"), so it no longer reads as a time of day. The Firm voice's 30, 15 and 1 minute lines name a concrete action. The dismiss control is a native bordered Dismiss button instead of a custom X. Color tracks urgency: neutral at T-30 and T-15, a yellow countdown in the last five minutes, and in the final minute the panel inverts to warm white with night ink (an early red panel read as an error and was replaced the same day). The full-screen dim is neutral black instead of amber. The panel is opaque instead of Liquid Glass and its window never animates in, which removes the flash of the previous desktop during a Space switch. Rollback is a revert; no stored data changes.
- [x] Make the warning notice something the person can act on (December 5, 2026). The notice offers Today's own hold-to-confirm actions at its compact size: "15 more minutes" and "Call it a day" at T-30 and T-15, "Call it a day" alone at T-5 and T-2, and nothing in the final minute, which is for saving work. Clicking the panel opens Curfew, as clicking a notification opens its app. The close button is a round control that brightens under the pointer, dims and shrinks while pressed, shows the pointing-hand cursor, answers Escape, and sits concentric with the panel's corner. Pointing at the panel lifts it a step (lighter fill, firmer edge). The window takes the first click and can become key without activating Curfew, so Tab, Escape and a held Space work after a click. The notice fades and slides in and out, fade only under Reduce Motion; its action buttons stand one night stop above the panel so they stay visible under Reduce Transparency. Early notices leave on their own after 20 seconds unless the pointer or keyboard is on them. The notice now counts to the curfew the person will meet, which during an override that re-locks is the override's end; before, it counted to the schedule's lock time that had already passed and sat at 0:00 for the whole override warning. It also leaves on its own as its countdown reaches zero instead of waiting for the next tick, so it never shows 0:00. The compact `TodayActions` size is copied byte for byte from the menu-bar work in progress so the two merge cleanly. Rollback is a revert; no stored data changes.
- [x] Let the curfew warning darken gradually (December 6, 2026). The screen's dim and the notice's color now follow one continuous dusk over the last five minutes instead of jumping at each stage. The dim is a vignette that is heavier at the edges and light over the center, so the work under it stays readable while the edges close in; under Reduce Transparency it is a flat shade. The dusk eases in, so it starts slowly and deepens toward curfew, and it moves a fraction of a percent each second with a one-second linear animation between ticks. The notice panel follows the sky as the sun sets: it starts in the active palette's dusk plum and deepens through violet into the solid night of the lock's panels, so it darkens with the dim and ends in the color of the lock that replaces it. An earlier version of this change ran the other way, from night up to the clay of "Call it a day", which brightened as the screen darkened; the earlier warm white final-minute panel read as a different component. The Firm voice's warning lines now say plainly what to do: "Start wrapping up.", "Finish this task. Don't start another.", "Save all your work." and "Save now. This Mac is about to lock." They replace "Finish what you can. Note where the rest stands." and its siblings, which read as riddles; Today, the lock screen's notifications and the notice all use them. The close button is the system close button (`Button(role: .close)`, icon only) in a small Liquid Glass circle, which draws at 17 pt; it is inset 11.5 pt so it stays concentric with the 20 pt corner, which takes priority over the spacing scale here. The countdown shows whole minutes ("5 min") until the final minute and seconds only within it, so the large number no longer ticks for five minutes. The word beside it is "left" ("30 min left", "0:42 left") instead of "until curfew at 6:00 PM": the sunset symbol and the stage line already say what it counts to, and the clock time repeated what the person set. Pointing at the panel firms its edge only; the fill belongs to the dusk. Rollback is a revert; no stored data changes.
- [x] Keep the curfew warning on screen while switching Spaces (December 6, 2026). macOS hides a window that joins every Space for the whole Space slide and shows it again about half a second after the slide lands, so a three-finger swipe between desktops uncovered the screen under the dim and took the notice away. A recording of the old build showed both gone for the slide plus about 0.6 s, and a side-by-side test showed the same for a plain window, a higher window level, `canJoinAllApplications` and the private sticky tag. The dim and the notice now keep one window per display per Space the person visits during the warning, and each slides in with its Space's content. AppKit can place a window only on the Space the person is on, so the first visit to a Space during a warning still shows the dim and notice when the slide lands, now as soon as macOS reports the Space change instead of on the next tick; every later swipe to that Space is covered throughout. The windows close together when the warning ends. The lock screen got the same change in the next entry. Rollback is a revert; no stored data changes.
- [x] Keep the lock screen covering the screen while switching Spaces (December 6, 2026). The lock's windows joined every Space, so macOS hid them for the whole Space slide and for about 0.6 s after it landed. A recording of the demo lock showed the desktop, the Dock and the menu bar through each Control-arrow switch. In the real lock the keyboard shield blocks Control-arrow, but a three-finger trackpad swipe still got through. The lock and the morning screen now keep one window per display per Space, like the warning. A return to a Space shows that Space's own window, so the swipe slides the lock in with it and leaves no gap. AppKit can place a window only on the Space the person is on, so the first visit to a Space during a lock still shows that Space for about one second, until the window arrives as soon as macOS reports the Space change. The coverage monitor reads the active Space's window, so it still sees a display left uncovered and recovers it as before. Each display's later windows share its first window's presentation, so a new Space's window does not replay the lock's arrival. Untested: whether a per-Space lock window covers another app's native full-screen Space on its first visit. The recordings exercised desktop Spaces only. Rollback is a revert; no stored data changes.
- [x] Stop the lock screen from being swiped away to another Space (December 7, 2026). The previous entry still left about one second of desktop on the first visit to a Space, and that gap is the bypass the lock exists to prevent. While the lock is up, the keyboard shield now also swallows the trackpad gesture stream the Dock uses for Spaces, Mission Control, App Exposé and Show Desktop (raw event types 29, 30 and 31, which CGEventType does not name), and the Control-1 through Control-0 desktop shortcuts. Control-arrow was already blocked. With every switch blocked, the lock never has to reach a new Space. The per-Space windows stay as a second layer for a switch nothing can intercept, such as another app activating on another Space. The shield needs Accessibility trust like the rest of it, so a Mac without that grant can still swipe. In-app trackpad gestures (pinch, rotate) also stop during a lock; scrolling still works. Checked on macOS 27 with a physical trackpad by running the same tap for 90 seconds while swiping between Spaces and up for Mission Control: it swallowed 830 type-29 and 152 type-30 events, saw no type-31 events, and the active Space never changed. The event types are undocumented, so recheck after a major macOS update. Rollback is a revert; no stored data changes.

## 3. Lockout Experience

- [x] Build full-screen lockout windows on all displays and spaces.
- [x] Add `.screenSaver`-level window behavior and input capture.
- [x] Add keyboard shortcut interception during lockout (⌘⇥, ⌘Q, ⌘⌥Esc, …).
- [x] Cover every display before starting the keyboard shield. Fade the lockout content in over three seconds inside an opaque, input-capturing window; show it at once for Reduce Motion. Correct the F3 and F4 Mission Control/Launchpad key codes and block Fn+H Show Desktop.
- [x] Implement rotating encouragement messages.
- [x] Implement lockout visual design (time, unlock time, optional stats card).
- [x] Respect accessibility settings: VoiceOver, reduce motion, reduce transparency; warning countdowns, lockout controls, and Settings tabs expose stable semantic accessibility values/identifiers for UI automation and assistive technology.

## 4. Shutdown Manager

- [x] Implement optional auto-shutdown delay setting (1-60 min, default 10).
- [x] Show lockout countdown UI for shutdown.
- [x] Request graceful app termination before shutdown.
- [x] Implement shutdown retry once after 60 seconds on failure.
- [x] Keep lockout active if shutdown ultimately fails.
- [x] Gate auto-shutdown UI/runtime behind Apple Events capability; release builds carry the entitlement while debug/ad-hoc builds hide the feature. The Settings panel and generated Info.plist now explain that Curfew asks `System Events` to shut down the Mac, and a denied Automation prompt now keeps lockout active without retrying while pointing users to **Privacy & Security → Automation → Curfew → System Events**.

## 5. Bypass Protection + Privileged Layer

> v0.1 ships an authenticated `SMAppService` LaunchDaemon. The legacy
> user-space respawn guard remains defense in depth, not the state bridge.

- [-] Package a real `curfew-daemon` helper for `SMAppService` install/status validation; jailbreak detection + shutdown enforcement remain deferred. The Xcode bundle phase now signs every embedded CLI/helper executable with the app's expanded signing identity, while explicitly unsigned CI builds skip that signing loop; an artifact-level test requires the daemon's non-empty TeamIdentifier to match Curfew's in signed builds. Signed-build install/reboot/uninstall validation remains an external release step. See `Documentation/RELEASE.md`. (v0.2)
- [-] Persist lockout state through the LaunchDaemon sentinel path; root-owned write semantics still need signed-build/manual validation. (`Documentation/RELEASE.md` now captures the exact manual checks; the actual proof still requires a signed build.) (v0.2)
- [-] Enforce coordinator-signed remote lock commands in the privileged daemon. The app stages only opaque `0.0.9` envelopes; the installed daemon wakes every 15 seconds, requires an authenticated account/device enrollment, fetches the bounded public JWKS from `curfew-sync.hypertext.studio`, verifies ES256 claims including the protocol `lock_device` kind, and feeds the effective deadline into the existing enforcement loop. A command is eligible only when its `statusVersion` and `scheduleDigest` exactly match the Mac's last locally recorded status publication; changing the local schedule invalidates an older coordinator snapshot before network delivery. Local MCP and remote MCP conform to one daemon-injected backend boundary: synchronization failures are isolated, durable deadlines remain enforceable during transport failure, and the strongest active deadline wins without transport-specific policy in the daemon loop. Inbox, result, and acknowledgement operations use no-follow directory descriptors, regular-file/link-count validation, bounded reads and enumeration, canonical hashed names, atomic rename, and root-owned Application Support directories rather than trusting the console user's tree. The daemon rejects partial oversized inbox batches for coordinator redelivery, atomically moves even nested or otherwise non-unlinkable overflow entries into a private sibling quarantine, and requires each decoded cursor to hash to its exact enumerated filename. This prevents poison-prefix starvation while ensuring authenticated sequence ordering covers the complete accepted batch. A durable two-phase exchange returns delivery acknowledgements and terminal results through the app, retaining them across offline retries until the daemon sees exact coordinator acceptance. When Curfew is running, that result is projected through the account-sync callback into the same stronger-only durable deadline and immediately presents the lockout surface. A proof-bound active remote override now suspends scheduled, wake-campaign, and daemon-issued lockouts for its exact enrolled device while preserving the durable deadline for automatic re-lock. Its independent 15-second poll cannot be stalled by other sync work, accepts the coordinator's whole-second or fractional UTC timestamps, and staggered stale-token failures share the already-rotated credentials instead of refreshing twice. The app mirrors the exact grant expiry into a separately signed daemon release without overwriting emergency break glass; the daemon accepts a valid bounded grant that began before a later lockout and stops honoring it at the coordinator's exact expiry. An authenticated no-active-override response clears both cached releases on the next poll, so cancellation or direct-grant revocation cannot leave the Mac open until the original expiry. The root-owned shadow is the authority while the login session is locked because macOS may data-protect the user's Application Support tree; model tests therefore inject temporary stores and never write synthetic deadlines into live user state. Debug and Release builds expose the helper install/status controls and continue app heartbeats to an installed helper; Debug targets staging while Release targets production. Signed-build installation and live coordinator proof remain incomplete. Rollback is to disable remote enrollment/transport while leaving the local daemon backend and durable local enforcement intact. (v0.0.2)
  The daemon's read-only status path now resolves both injected backends without transport synchronization. A released local candidate is filtered before deadline composition, so it cannot mask an active remote deadline; local shadow mirroring remains on the serialized status path while remote discovery stays on its separate queue. This changes no wire format or installed state. Package-level coverage runs without launching the app; signed-install and live coordinator acceptance are still required. Rollback restores the prior composition root and backend read method.
- [x] Implement user-space respawning LaunchAgent (`PersistentLockdown`) for v0.1 bypass deterrence.
- [x] Register login items for compatibility requirements. (v0.2)
- [x] Implement event tap behavior for keyboard shortcut interception during lockout.

## 6. Extension and Override Systems

- [x] Implement weekly extension budget (default 3/week, 15 min each).
- [x] Restrict extension requests to warning phase only.
- [x] Implement deliberate extension activation (hold-to-confirm, 2-second hold).
- [x] Implement extension reset day configuration (default Monday).
- [x] Enforce override limit (default 2/week).
- [x] `curfew-ctl override` CLI command.

## 7. "Convince Me" Unlock Flow

- [x] Add subtle lockout entry point: "Need to get back in?"
- [x] Enforce 5-minute cooldown before unlock request form.
- [x] Require minimum 50-character justification.
- [x] Add consequence confirmation with hold-to-confirm.
- [x] Grant time-limited unlock (default 30 min), then re-lock automatically.
- [x] Log timestamp/device/reason/granted duration for each override event.

## 8. Menu Bar UI + Core Screens

- [x] Build menu bar icon state system (green/amber/red/gray/lock).
- [x] Implement popover: countdown, schedule, extension action, quick links.
- [x] Build primary app window (Overview, Configuration, Getting Started).
- [x] Build Settings sections: schedule, enforcement, integrations, devices, license, advanced.
- [x] Build "This Week" retrospective in app UI.
- [x] All UI colors system dark mode adaptive (NSColor dynamic provider).
- [x] Native macOS TabView in Settings window; flat layout in sidebar configuration pane.

## 9. Calendar Integration (Pro)

- [x] Add EventKit permission flow (`CalendarMonitor.requestAccessAndSync()`), injecting `NotificationCenter` so tests isolate activation notifications from the shared test host.
- [x] Fetch today's non-all-day events, expose `todayEvents`, `hasCurrentEvent`, `nextEvent`.
- [x] Refresh every 5 minutes.
- [x] Gate behind `featureFlags.calendarEnabled` + `licenseGate.isProUnlocked`.
- [x] Surface auth status and grant-access button in Settings → Integrations.
- [x] Show calendar events on lockout screen and This Week view. (v0.2 UX polish)
- [x] Detect meeting overlaps 1 hour before curfew and offer extension prompt. (v0.2)

## 10. CloudKit Sync (Pro)

- [x] Per-record CloudKit schema (`Settings`, `Device`, `DeviceActivity`, `LockoutState`).
- [x] Last-write-wins conflict resolution on `modifiedAt`.
- [x] Graceful handling of missing container / unauthenticated (`CKError.isExpectedAbsence`).
- [x] Gate behind `featureFlags.cloudSyncEnabled` + `licenseGate.isProUnlocked`.
- [x] `cloudKitSyncEngine.push()` on every settings mutation.
- [x] `CKDatabaseSubscription` registered for silent-push sync on remote changes.
- [x] `DeviceRegistry` 60 s heartbeat + active-device detection (120 s freshness).
- [x] `LockoutState` published on phase transitions for warning handoff between devices.
- [x] Active-device-aware shutdown delay (active follows configured delay; idle uses 2 min).
- [ ] CloudKit container provisioned in App Store Connect. (`Documentation/RELEASE.md` lists the production container/schema validation steps; execution remains external.) (morning task)
- [x] Sync status UI in Settings → Devices.
- [x] Device list management (live list + last-seen + active pill).

## 11. Activity Log + Retrospective

- [x] SQLite storage with rolling retention (direct `sqlite3` C API, no GRDB). Retention is 400 days (`JournalRetention`) so the Journal year view and year in review can read a full year and its comparison.
- [x] Record how each working day ended (`day_ended`) and whether the one thing was done (`one_thing_answered`); build `JournalDayRecord`, period summaries, patterns, trend lines and year totals in CurfewKit.
- [ ] Update the published privacy and retention policies from 52 weeks to 400 days before releasing the longer retention.
- [ ] Remove `ActivityRollups`, the weekly lockout count and the streak once the Journal no longer reads them (deprecated now).
- [x] Replace the Journal screen with the approved prototype: a week, month and year range in the toolbar; one headline sentence; four tiles with comparisons and trend lines; the "When you stopped" chart (a grid of every working day in year range) with hover and keyboard detail; three pattern cards that say how many days they rest on; overrides in the person's words; and the "Every day" table that opens each evening. The Journal no longer reads the weekly rollup or the streak, so `ActivityRollups` now only feeds Today, the widget and `curfew_get_weekly_summary`. The old week chart, rating trend and unused `ThisWeekView` are deleted. Prompts open from the toolbar; reflections export as Markdown or JSON and activity as CSV for the shown period. Debug demo launches carry the Journal sample history; Release builds contain none of it. Roll back by reverting the Journal views; the day records are untouched.
- [x] Year time card at the head of the Journal's year range, replacing the year in review card. A portrait 8:11 card with the real Horizon sky (sun on the horizon), one headline value, one line of words, a punch pattern cut through the stock and a footer with working days and evenings the lock ended. The person customizes it in place like a widget: Customize settles the card and shows an options panel beside it (under it on a narrow stage), with the card as the only, live preview: segmented controls for Stock (Night or Paper, following the appearance until chosen), colour swatches for Sky (Sundown, Desert or Polar, following the theme until chosen), Punches (Calendar: a slot per working day in week columns over two half-year bands, a hole for each evening out before curfew; Skyline: one hole per evening the person stopped themselves, binned at 5, 10 or 15 minutes either side of the curfew line, with the bin width, range and columns per bin chosen so holes stay a comfortable size) and Headline (evenings out, usual time out, longest run). Shuffle picks a random card, Done or Escape leaves editing, and choices persist in the app's preferences (`journal.timeCard.choices`). The card always sits on a stage that contrasts with its stock, pale for Night and night-coloured for Paper, so the holes read as holes; the drop shadow is cleared at every hole. Share uses the system share sheet; the card drags out as an image and has Copy image and Save image in its context menu. The export is the card on its stage at 4:5, 800 by 1000 points at 2x, named `curfew-time-card-YEAR.png`. The too-few-days rule is unchanged (20 working days with a stop time). The old marks, totals row and their art are deleted. Coverage: `JournalYearReviewTests` and `JournalTimeCardTests` for the model, `DestinationSnapshotTests/testRenderJournalTimeCard` for renders. Roll back by reverting the Journal time card files; day records and settings are untouched, and the stored choices key is then ignored.
- [x] Hours-based and combined curfew modes (lock after N hours of active work; per-day toggle in the schedule editor).
- [x] `WorkTimeAggregator` computes active-minutes-today from ActivityStore + idle windows.
- [x] The weekly rollup is memoised on `(weekStart, activityMutationCount)` so the tick loop stops rerunning the query every second.
- [x] Per-day schedule exception seam (`DayRuleException` struct) — Codable-compatible for future holiday pickers.
- [x] `ActivityRecorder` writes lifecycle/extension/override events.
- [x] `ActivityRollups` computes daily/weekly aggregates.
- [x] `IdleWatcher` detects idle periods (5-min cutoff).
- [x] "This Week" view in app UI, since replaced by the Journal.
- [x] CSV export, from the Journal's Export menu for the shown period. (v0.2)
- [x] Device-attributed insights. Surfaced in `curfew_get_weekly_summary`'s `overrides_by_device` field. The unused `ThisWeekView` that also showed it was removed with the Journal redesign.

## 11.5 Audit log

Distinct from §11: the activity store is a queryable rollup that feeds the
retrospective, so it records the dozen event kinds the UI aggregates. The audit
log is a low-level, append-only, human-readable record of what Curfew _did_ —
including the decisions that never surface in the UI, such as a deferred
schedule change, a consent verdict on an MCP request, Accessibility trust lost
mid-lockout, and every action the root daemon takes. Format specification:
[`Documentation/audit-log.md`](./audit-log.md).

- [x] JSON Lines records with schema version, ISO-8601 timestamp with offset, per-stream sequence, writing stream, actor, event type, and before→after state.
- [x] Separate file per writer — app under `~/Library/Logs/Curfew/`, root daemon under `/Library/Logs/Curfew/` — so the two never interleave and no cross-privilege lock protocol is needed.
- [x] SHA-256 hash chain per stream, spanning rotations, recovered from the file on restart. Tamper-_evident_, not tamper-proof; the daemon stream is root-owned and therefore the stronger of the two.
- [x] Size + age rotation with a 25 MiB per-stream ceiling (5 MiB × 5 segments) and 90-day retention on rotated segments.
- [x] Redaction: reflection prose and override justifications are never written; a length and a truncated digest go in their place. MCP tool arguments are digested for the same reason.
- [x] Wired to enforcement phase transitions, lockout start/end with an end reason, schedule requested/deferred/applied/cancelled, extension and override grants and refusals with budget, MCP consent verdicts with the calling origin, app launch/quit/permission/respawn-guard state, presence, and the app-side auto-shutdown workflow.
- [x] Daemon wiring, split by layer: `main.swift` records what it _read_ (deadline, heartbeat, live claims, break-glass release) and `DaemonEnforcementRuntime.apply` records what was _done_ (shutdown issued, cancelled with a reason, held, stand-down, deferral window opening and closing). The same branch that calls an effect writes its record, so the log cannot report a cancellation that never happened.
- [x] Observation records extracted from `main.swift` into `DaemonAuditObserver` so they are reachable by tests. They were a private function in a top-level script and shipped one-directional: break-glass recorded its start and never its end. Every dimension is now asserted in both directions.
- [x] `daemon.shutdown_issued` is written from the launch result rather than before it, so a `/sbin/shutdown` that fails to start records only `daemon.shutdown_failed`. The log cannot assert a root shutdown that never happened.
- [x] Protected-work carve-out events: `protected_work.active` / `.cleared`, `break_glass.observed`, `daemon.shutdown_cancelled`, `daemon.shutdown_held`, `daemon.stand_down`, `daemon.deferral_opened` / `.closed`, plus the app-side `shutdown.deferred` and `shutdown.released_by_break_glass`.
- [x] MCP consent resolution is split by _who decided_ (`approveMCPRequest`/`denyMCPRequest` for the consent sheet, `autoApproveMCPRequest`/`denyMCPRequestByPolicy` for the policy engine) so the actor is structural. The first shape shared one function between human clicks and automatic policy and recorded every policy refusal as a user decision, and every auto-approval twice.
- [ ] Attribute `curfew-ctl` separately from `curfew-mcp`. Needs a `client` field on `MCPPendingRequest`, which is a `curfew-protocols` change and therefore a three-repo ceremony.
- [x] Read retained app/daemon audit segments with `curfew-ctl audit --since`, date filtering, limits, and JSON. App UI presentation remains separate.

## 12. WidgetKit (Pro)

- [x] Small widget: phase-tinted Gauge ring with in-ring phase icon and time remaining.
- [x] Medium widget: phase + remaining + schedule window.
- [x] Large widget: full status, lock/unlock times, streak pill, 7-day sparkline.
- [x] Mirror widget settings + activity data into shared widget storage so the future extension can read state without the app's private defaults domain.
- [x] `CurfewWidgetProvider` reads mirrored settings/activity data from shared widget storage; timeline produces per-warning-stage entries (T-30/15/5/2/1/0) within the next hour plus 15-min coarse entries.
- [x] Gate behind `featureFlags.widgetKitEnabled` + `licenseGate.isProUnlocked`.
- [x] Xcode Widget Extension target wired in project.
- [x] Wire timeline updates to enforcement phase AND warning-stage transitions.

## 13. MCP Server (`curfew-mcp`)

- [x] `curfew-mcp` executable target (stdio MCP server, JSON-RPC 2.0).
- [x] Read tools: `curfew_status`, `curfew_schedule`, `curfew_budget`, `curfew_activity`, `curfew_request_status`, `curfew_get_time_remaining`, `curfew_get_weekly_summary`.
- [x] Read-only reflection tool: `curfew_get_reflections`; no MCP tool can write a user's reflections.
- [x] Write tools (queued by default): `curfew_request_extension`, `curfew_request_override`, `curfew_set_schedule`.
- [x] Streamable HTTP transport on localhost:9847 (opt-in; Settings → Advanced).
- [x] Unix-socket IPC seam between `curfew-mcp` and the running app (queue fallback today; POSIX listener in a follow-up).
- [x] Claude Desktop auto-detection and one-click registration from Settings.
- [x] `AIConsentPolicy`: queue (default), autoApprove, deny.
- [x] `MCPConsentSheet` for user approval of queued write requests.
- [x] Settings → Integrations: MCP toggle, Claude Desktop config copy, consent policy picker.

## 14. CLI (`curfew-ctl`, beta)

- [x] Validate a routine signed app update while production accounts stay online. Public activation still requires owner acceptance.

The CLI remains in beta until launch blockers and installed-artifact acceptance pass. Commands and output may change.

- [x] Label the CLI beta in the README, website, and user guide.
- [x] Connect release notes to the download page, release archive, and CLI guide. The public links ship with activation.
- [-] Resolve CLI override rejection, budget reset accuracy, inactive schedule reporting, JSON/error handling, documented arguments, audit export, and recovery verification before general availability.

- [x] `status` — fresh app-observed enforcement phase and time remaining (plain + JSON); unavailable observations remain unknown.
- [x] `schedule show` — today's and full weekly schedule.
- [x] `budget` — extension and override budgets remaining.
- [x] `activity` — recent activity log entries.
- [x] Reject the legacy `override` command immediately and explain the required in-app confirmation.
- [x] Bundled at `Curfew.app/Contents/Resources/curfew-ctl`.
- [x] Provide Homebrew installation and a shared installer for Settings and `setup --apply`; preserve existing commands, shell contents, ACLs, extended attributes, and repeat-install timestamps.
- [x] Add versioned JSON, documented error codes, seconds for durations, examples-first help, version reporting, shell completion, terminal paging, and safe interruption handling.
- [x] Provide approved extension requests, request-result lookup, protected-work JSON, and retained audit export.
- [x] Add CLI schedule editing only after accepted schedule changes and request outcomes recover together after a crash. `curfew-ctl schedule set` writes through the same durable schedule journal as the app.

## 18.1 Distribution scaffolding (you complete externally)

- [x] `web/worker/wrangler.toml.example` + `scripts/license-worker.mjs` — one
      template-only Worker path with caller-owned rendered config and no
      committed identifiers or secrets.
- [x] `Casks/curfew.rb` — Homebrew Cask formula with signed release URL and zap paths.
- [x] `scripts/gen-sparkle-keypair.sh` — uploads the private Ed25519 seed directly to the GitHub secret and prints only the public key.
- [x] `scripts/generate-appcast.sh` — CI-invoked Sparkle appcast builder.
- [x] `scripts/release-checklist.md` — exhaustive external-setup sequence.
- [x] `scripts/uninstall.sh` — standalone uninstaller mirroring the in-app flow.
- [x] In-app uninstall flow (Settings → Advanced → Uninstall).

## 15. Curfew Plus Licensing

- [x] Ed25519 offline license key verification (`LicenseGate` + `CryptoKit`).
- [x] License key format: `{base64url(payload)}.{base64url(signature)}`.
- [x] `LicenseView` in Settings — activate/deactivate, Pro status display.
- [x] `ProGate<Content>` generic view wrapper gates CloudKit, WidgetKit, Calendar.
- [x] `PurchasePromptView` — feature name, description, upgrade link.
- [x] Envelope v2: signed JSON bytes, `curfew-plus`, lifetime/subscription claims, expiry and refresh token.
- [x] `web/worker/` — pnpm-locked issuer source plus local tests and template-only Wrangler config.
- [x] `scripts/license-worker.mjs` — explicit-path keygen, fail-closed config validation, dry-run and HTTPS health verification.
- [x] Caller-owned rendered Worker configs resolve the entry point from the clone, so a fresh-clone dry-run and dashboard bundle do not need a repo-local config workaround.
- [x] `Documentation/license-worker-bootstrap.md` — fresh-clone bootstrap and rollout boundary.
- [x] Production Ed25519 public key embedded; the matching private seed is retained only outside the repository for Worker secret provisioning. The verifier is rotated whenever a prior signer is unavailable or exposed; an exposed draft is discarded before it can reach Worker runtime. The matching Worker secret must be rotated with the deployed app verifier before distribution.
- [x] Initial-release app UI has no hosted checkout destination. Existing keys can
      still activate locally; a future checkout change must follow the separate
      production purchase-to-license verification gate.
- [ ] Production Curfew Plus Stripe products, Worker secrets, webhook, and
      purchase-to-license delivery verified. Keep the landing sale gate closed
      until this external launch gate is complete.
- [x] `node scripts/license-worker.mjs keygen` — envelope-v2 Ed25519 keypair generation.
- [x] `web/worker/src/` — Cloudflare Worker: Stripe webhook → signed key.
- [x] Placeholder public key replaced with the embedded release public key; release CI rejects the all-zero sentinel if it returns. Matching private-key availability remains part of Worker deployment evidence.

## 16. Onboarding

- [x] First-launch getting-started window.
- [x] Persist one-time first-launch setup state.
- [x] First-run setup is three steps plus an optional closing step: the curfew and days, Accessibility (with a floating drag panel beside System Settings) plus optional notifications and the Curfew helper, then tonight's curfew with a lock preview, then one optional Curfew Plus offer with sign-in for existing owners. Setup reopens at the step reached until completed; health warnings stay hidden until then; an absent helper is healthy.
- [x] First-run setup redesigned around the Horizon sky: a welcome that plays one day, then one thing per screen (the curfew time, with unlock and days behind "Change"; Accessibility alone; the two optional asks; the summary), with the heading and the buttons in the same place on every screen, every action a real button, and the sky filling the window with no ground strip. The sky is a forward-only story and each screen arrives as it settles. Every screen rests on a twilight or night sky where its text measures 4.5 to 1. What changed for people: a welcome before the first question, no "Step n of 3", the optional asks moved after the commit onto their own screen with Continue as the skip, and a 720 by 520 window. The commit rule is unchanged: an explicit schedule choice and real Accessibility trust. Rollback is a revert of the setup view files; saved progress keeps its raw values, so an older build still reads it.
- [ ] Watch the redesigned setup on a signed build: the welcome's day at display rate, the sweep between screens, and Reduce Motion.
- [ ] Verify the Accessibility drag, notification and helper prompts, and lock preview on a signed build on a real Mac.
- [ ] Add dedicated Sign in with Apple, Google and passkey buttons to the closing step once the account service exposes provider-specific sign-in.
- [x] Setup completion requires an explicit schedule choice (or "No schedule yet") and real Accessibility trust.
- [x] Anti-bypass: onboarding mutations route through `queueScheduleUpdate`.
- [x] Onboarding relaunch from Settings.
- [-] Setup navigation must work before the main workspace has opened. Queue
  early window requests, dismiss setup through its own scene, and retain the
  Schedule destination when its editor first opens. Router behavior is covered
  locally; installed graphical acceptance remains required.

## 17. Distribution and Operations

- [x] `.github/workflows/ci.yml` — format + lint + test + build on push/PR.
- [x] Local and release checks use the same verified SwiftFormat release,
      with a shared user cache and explicit archive/executable integrity checks.
- [x] `.github/workflows/release.yml` — archive + sign + notarize + DMG on tag push.
- [x] `scripts/build-dmg.sh` — `create-dmg` wrapper.
- [x] MIT `LICENSE` file.
- [x] README rewrite: three-horizon pitch, MCP setup, CLI usage, Pro features, architecture.
- [x] `CONTRIBUTING.md`, `PRIVACY.md`, `Documentation/ARCHITECTURE.md`, `Documentation/RELEASE.md`.
- [x] Signed-build validation runbook for shutdown, Widget, helper, Sparkle, notarization, and DMG installation lives in `Documentation/RELEASE.md`.
- [-] Standardize the landing frontend on native Astro public/dist builds and the pinned Worker tools. Manual staging must select exact successful main website/docs output, use its separate credential, and verify main before publication. Accept isolated routing, staff Access protection, bindings, Mintlify proxy behavior and native rollback before production cutover. Coordinate the signed appcast publication destination with the native release owner; a first signed app release is not required for frontend migration.
  - Administer managed Custom Domains separately from restricted Worker deployment configuration. Preserve account/coordinator routes and verify domain association, selected-version bindings, TLS and public delivery. Pages is not a frontend recovery dependency.
  - [x] Accept the marketing Account navigation handoff to the existing environment-specific portal without redirecting credentials, request bodies or authentication callbacks. Keep site and portal routes on separate hosts; overlapping ownership must fail closed instead of looping.
  - [x] Publish the accepted Mintlify proxy configuration on the production marketing Worker after cutover approval. Preserve the HTML compatibility asset and existing account service ownership.
- [x] Account-era landing contract — every public header links to the optional
      same-origin account portal, Android is labeled as coming soon, and the
      privacy, security, retention, purchase, recovery, and remote-unlock
      boundaries are published without implying that Google Play Services are
      required. Product behavior checks remain in CI.
- [x] Mintlify documentation source lives in `web/docs/`.
- [-] Publish reviewed `main/web/docs` source through the existing Mintlify Git
  connection. Preserve guide bookmarks, canonical URLs and the MCP alias.
  Accept navigation, anchors, assets, search and browser behavior on protected
  Worker staging before the approved public cutover. Preserve the existing
  public documentation through preview acceptance.
- [ ] Apple Developer credentials in GitHub secrets. (external launch gate)
- [x] Serve the public frontend through the native Cloudflare Worker with
      managed domains; keep Pages and Vercel out of frontend deployment.
- [x] Cache the web workspace's TypeScript checks in Studio's private signed
      Workers/R2 cache using a Curfew-specific namespace and workload identity.
      Trusted main checks use short-lived authentication; PRs stay local-only.
- [x] Homebrew Cask. `Casks/curfew.rb` follows the published release; it moves to a new version once that version's DMG is public.
- [-] Sparkle autoupdate scaffolding present; framework wiring + signed appcast
  flow still pending. v0.1 releases publish only the notarized DMG. (v0.2)
- [x] Support an isolated `curfew-license-staging.hypertext.studio` license
      Worker configuration for Stripe test-mode staging, with a distinct KV
      namespace and secrets; alternate Worker hostnames fail closed.
- [x] Stripe Sandbox staging proof: an isolated `$1` test-only payment link
      completed with Stripe's `4242` test card; the fresh
      `checkout.session.completed` and `invoice.paid` deliveries both returned
      `200`, and the issued license was retrieved from the staging Worker. No
      live Stripe card, live payment link, or production Worker was used.

## 17.5 Enforcement audit closure (2026-05-18)

Every finding in `audir-our-core-feature-vectorized-sutherland.md` is closed
in this branch. The audit's M1 (uninstall during lockout) was reclassified
as an opt-in feature per the user's product direction and is not blocking.

### Phase 1 — trivial bypasses (v0.1.x)

- [x] **C1** — `CURFEW_SKIP_ENFORCEMENT` is honored only in Debug; Release always arms.
- [x] **C2** — `PersistentLockdown` auto-installs in Release via the new `RespawnGuardControlling` seam; Debug uses `NoOpRespawnGuard`.
- [x] **C5** — `SchedulePolicyEngine.classifyChange` covers `mode` and `hoursLimitMinutes`; mode flips and hours-budget bumps trigger the 24-hour cooldown.
- [x] **C7** — `applyPendingScheduleIfNeeded` defers `.weaker` pending changes during active lockout.
- [x] **M3** — Accessibility-trust state is read from `AXIsProcessTrusted` at
      launch, on each enforcement tick, and whenever the app becomes active;
      the Overview banner deep-links to System Settings. Interactive builds now
      reject an unresolved signing identity instead of producing an ad-hoc app
      whose changing code hash makes an enabled TCC row misleading.

### Phase 2 — v0.2 hardening

- [x] **C3** — Privileged daemon now enforces: detects stale app heartbeat during lockout and invokes `/sbin/shutdown -h +1` as root.
- [x] **C4** — Daemon shadow-copies the durable record to `/Library/Application Support/Curfew/lockout-deadline.json` so a user delete of the user-side file can't end-run the deadline.
- [x] **C6** — `request_override` removed from the MCP tool surface; the friction model (cooldown + reason + hold) stays in-app where it belongs.
- [x] **M2** — `LockoutKeyInterceptor` blocks Cmd-W/H/M/backtick, F3/F4/F11/F12 alongside the existing Cmd-Tab/Q/Space/Opt-Esc set.
- [x] **M4** — Daemon issues shutdown directly via `/sbin/shutdown`; AppleScript path stays as fallback when daemon isn't installed.
- [x] **M5** — `LockoutDeadlineStore` persists the active window; the model overrides the engine back to `.locked` when the deadline hasn't passed.
- [x] **M6** — `MCPRequestSigner` HMACs every queue entry with a per-install secret; unsigned/forged requests bypass `.autoApprove` and fall to the consent sheet.
- [x] **M7** — `onSettingsReceived` defers a `.weaker` remote schedule into `pendingScheduleChange` when the device is locked.
- [x] **M8** — `ExtensionBudgetTracker` reconstruction preserves `lastResetBoundary` via the new `seedLastResetBoundary` init param.

### Phase 3 — minor + arch

- [x] **m1** — T-30/T-15 docstring matches the actual notification-only behavior (overlay starts at T-5).
- [x] **m2** — `ActivityStore` opens with WAL + NORMAL synchronous; mid-write power loss rolls back instead of corrupting rows.
- [x] **m3** — `mostRecentResetBoundary` returns `nil` on pathological calendar arithmetic instead of falling back to today.
- [x] **m4** — `Weekday(from:)` logs a warning before its Monday fallback so unexpected calendars produce telemetry.
- [x] **m5** — Widget shared state carries a live `WidgetEnforcementSnapshot` written on every phase transition.
- [x] **m6** — License re-verifies on day rollover so a tampered UserDefaults can't keep Pro alive indefinitely.
- [x] **A1** — `LockoutDeadlineRecord` carries a backward-compatible UUID; the daemon's active deadline is authoritative over missing or weaker user-side state.

## 17.6 On-device presence detection (2026-08-08)

Closes the two founding-document claims that HID idleness alone could not
support: "Curfew can detect whether I am actually at my computer working" and
"if I am distracted, Curfew will warn me to get back to work". Full
specification — captured / derived / retained, consent, limitations — is in
`Documentation/presence-detection.md`.

- [x] **P1** — `PresenceFusion` crosses `IdleWatcher`'s verdict with a camera
      person signal into four states: `working`, `present_idle`, `absent`,
      `unknown`. HID activity wins outright; `unknown` is the honest answer when
      there is no camera signal and is never collapsed into `absent`.
- [x] **P2** — `VisionCameraPresenceSensor` detects a human shape on-device with
      `VNDetectHumanRectanglesRequest`. No identification, no face print, no image
      written or transmitted; frames exist for one Vision call and only a boolean
      survives.
- [x] **P3** — `PresenceMonitor` is the sole caller of `start()`, gated on the
      user's setting **and** live TCC authorization, rechecked every tick so a
      revocation in System Settings takes the camera down within a second.
- [x] **P4** — `PresenceDetectionPolicy` defaults to `cameraEnabled: false`, and
      every decode path (including a settings blob predating the feature) falls back
      to that default. No migration turns the camera on.
- [x] **P5** — `NSCameraUsageDescription` set on both Debug and Release app
      configurations; `enablePresenceDetection()` prompts before persisting intent,
      so a refused grant never leaves a stored intent to run a camera.
- [x] **P6** — `CameraLiveIndicator` renders in Settings and the menu-bar
      popover only while a session is live, alongside the system's own green light.
- [x] **P7** — `DistractionWarningPolicy` nudges a sustained present-but-idle
      user during `working` / `warning` only, never at an empty chair, never during
      lockout or a day off, and at most once per repeat window.
- [x] **P8** — Five audit events (`presence.state_changed`,
      `presence.camera_started` / `_stopped`,
      `presence.camera_authorization_changed`, `presence.distraction_warned`) follow
      the existing envelope. `presence.changed` is unchanged so existing parsers keep
      working. No record can carry image data.
- [x] **P9** — Observation staleness (20 s) decays a wedged capture session to
      `unavailable` rather than pinning a verdict; a future-dated reading is
      rejected so a backwards clock step cannot extend a reading's life.

Risk and rollback: the feature is inert until switched on, so the rollback is
the shipped default. Reverting the commit removes the camera code entirely; a
persisted `presence.cameraEnabled: true` on an older build decodes into an
unknown key and is ignored.

## 17.7 Task-scoped browser enforcement (2026-09-08)

This slice adds Curfew's local policy authority, direct Docket client, signed
native host, Chrome extension, and local Settings controls. Signed-app/Web Store
release verification remains a separate delivery task. The
architecture and privacy limits are in `Documentation/browser-enforcement.md`.

- [x] Normalize only HTTP and HTTPS destinations. Curfew removes credentials,
      query strings, fragments, and default ports before a destination reaches
      policy or review. All stored scopes use one validated constructor. Invalid
      or cross-origin recommendations cannot broaden access.
- [x] Build the allowlist from the configured Docket web origin, task
      references, and mappings that select exactly one task, project, or label.
- [x] Retain the current task whenever Docket returns a null active-work task.
      Read that exact task even when tracking says running or paused. End the
      session when any active-work task is completed, canceled, or archived.
      End a retained session when its exact task returns an `archivedAt`
      timestamp. Missing and unauthorized task resources fail closed.
- [x] Revoke grants when the task changes. Limit grants to 30 minutes and
      denial cooldowns to five minutes.
- [x] Permit one 15-minute break for each transition into paused or idle. A
      running observation cancels the break and creates eligibility for a later
      pause or idle transition.
- [x] Fail closed for unknown destinations when Docket or Athena is unavailable.
      Curfew retains known scopes while it marks the connection unhealthy.
- [x] Register a public OAuth client with Docket on first use. Store the issued
      client identifier and rotating tokens in the separate
      `studio.hypertext.curfew.docket` Keychain service. Reject duplicate callback
      security parameters and responses over 32 KiB. Match the flavor-specific
      callback with AuthenticationServices' `Callback.customScheme` API.
- [x] Cache Docket credentials once per process without making refresh recovery
      depend on a complete access-token record. A stored rotating refresh token
      remains usable when the access token or expiration is absent.
- [x] Poll `docket://hub/active-work` every 30 seconds without a session and
      every five seconds while Curfew retains a session. Reject responses whose
      Docket observation time moves backward.
- [x] Parse one real Streamable HTTP SSE message. Require JSON-RPC 2.0, the
      negotiated MCP version, and the request's exact identifier. Coalesce
      concurrent initialization. Limit MCP responses to 1 MiB. Retry once after
      a 401 or dead session, and fail closed after the second failure.
- [x] Bind an Athena result to the session that requested it. Discard a late
      grant, challenge, or denial after a task switch without changing the new
      task's grants or cooldowns.
- [x] Write `browser.destination_reviewed` for each accepted Athena result.
      Store only the hostname, decision, and scope kind. Discarded stale-session
      results and private review text never reach the audit log.
- [x] Expose only the task ID and title in browser policy snapshots. Keep base
      scopes separate from temporary grants, and evaluate grant and break expiry
      against the current time after cache restoration. Keep Docket descriptions,
      project summaries, labels, and raw references inside Curfew.
- [x] Connect the policy coordinator to the app lifecycle and signed persistent
      policy snapshot through the flavor-isolated native host. Persist only the
      retained session, organization, and task identifiers needed to resolve an
      idle restart without weakening fail-closed behavior for old records or
      failed exact-task reads.
- [x] Build the `@curfew/chrome-extension` MV3 package. Block only top-level HTTP
      and HTTPS navigation, install a missing base block before validated allow
      rules, replace a persisted ruleset atomically, wake at grant or break
      expiry, long-poll signed policy revisions with one watcher, retain the
      30-second refresh as recovery and heartbeat fallback, route blocked tabs
      through opaque request IDs, and retain one original justification only
      while its targeted challenge can continue across reload. Keep startup
      alive after cached storage or DNR restoration fails, install block-only
      recovery when Chrome permits it, and request fresh policy without a
      manual extension reload.
- [x] Package 16, 32, 48, and 128 pixel Chrome icons as transparent-padded
      exports of the shipping Curfew app icon. Reject icon drift in tests.
      Require a separate, matching Web Store public key and item ID for
      production builds. Produce an upload ZIP containing only the current
      production build files.
- [x] Add one Task Browser Enforcement panel. Persist the two setup facts and
      validated mappings locally. Show authorization, poll, extension, host,
      active-task, and readiness state. Show `Never` before Chrome sends its
      first heartbeat instead of formatting the store's sentinel date. Keep the
      toggle gated until setup has succeeded once, and expose the reducer's one
      fixed 15-minute break.
- [x] Add Debug-only Settings and blocker fixtures that use temporary or
      in-memory state. Remove blocker fixture data from production output.
- [-] Ship and verify the Chrome extension and native messaging host with a
  signed app. The Web Store draft, production extension identity, Settings
  acceptance, uninstall cleanup, and release rollback drill remain open.

## 18. Verification (v0.1 release candidate)

- [-] Prove remote account enrollment and signed phone-to-Mac lock/unlock with
  an isolated Hypertext Studio development app. The additive `StudioDev`
  configuration builds `Curfew Studio Dev.app` with distinct app/widget IDs,
  App Group, daemon label, local state, Keychain services, and callback
  scheme; Debug and Release identities are unchanged. A Studio-bundled
  helper recovers its flavor from the app even if launch environment is
  missing or conflicting. Studio Dev does not claim the personal Chrome
  native host, cannot issue or cancel root shutdown, yields remote lock
  acceptance and daemon effects to a live higher-priority Curfew, and
  uninstalls only its own state. Studio uninstall unregisters its daemon
  and login item before erasing state; if either unregister fails, it
  leaves the app and saved state in place with an actionable error.
  Focused tests and an unsigned artifact build cover these boundaries.
  The release-contract test also checks that both Debug and StudioDev
  compile embedded tools for staging while Release does not.
  The Studio App ID and App Group are registered in Apple Developer;
  provisioned company signing and installation of the isolated Studio Dev
  app have been observed. Its account enrollment reached the Recovery Key
  acknowledgement. As of 2026-10-12, launchd reports the Studio helper
  registered with a 15-second interval and last exit code zero. Codex's
  authenticated MCP connection previously reported the Mac online with fresh native
  status after curfew-sync PR #42. The previously authorized command
  `d5c310ce-7bcf-4ce8-9cd0-87c98ba3a50a` has an applied receipt at
  `07:00:55Z`, with deadline `07:05:55Z`; the app audit stream records
  leaving the locked phase at that deadline. This does not establish
  visible blocking, Claude phone execution, or remote unlock. Those
  remain unverified; do not send another lock to repeat this check
  without renewed user direction. An unsigned build alone is not a
  release or runtime proof. Operationally, install only the correctly
  provisioned Studio app after comparing the built team, entitlements,
  destination, and personal install. Rollback removes only the Studio
  bundle and its flavor-scoped state; do not run the production uninstall
  script or change the existing personal App IDs. The protocol consumer
  now pins the separately released 0.0.11 contract; this is not signed
  installation or phone-to-Mac proof.
  Latest signed-update verification supersedes the earlier readiness result:
  the installed app is offline, the existing helper registration lacks its
  authenticated XPC endpoint, and Codex requires fresh OAuth authorization.
  Reconnect navigation fails in both Chrome and the hidden in-app browser,
  while ordinary sign-in loads. Staging logs identify D1 daily write quota
  exhaustion in authorization and token refresh; retry saved credentials
  after the quota reset before requiring another sign-in.
  Preserve the running helper and protected state until trusted maintenance
  is available; see the current findings in
  `Documentation/remote-mcp-acceptance.md`. No new control command was sent.
  Superseding acceptance on 2026-10-13: after the signed Studio Dev app
  launched armed and healthy, a separately authorized five-minute Codex
  Staging command had an applied daemon receipt, a live locked report, an
  installed-app `lockout.started` event, and an opaque full-screen Curfew
  window. At the deadline, the report returned to working, the app logged
  `lockout.ended`, and that window disappeared. This proves physical
  enforcement and natural release for the signed dev app and Codex staging
  connector; it does not prove Claude-phone execution, remote unlock, or a
  downloadable production release. Do not repeat device-control commands
  without new authorization. See `Documentation/remote-mcp-acceptance.md`.
- [-] Make local status readers report observed enforcement rather than a
  schedule-only prediction. During the verified remote lock,
  `curfew-ctl status` said `working`; local MCP's `curfew_status` and
  `curfew_get_time_remaining` use the same independent engine evaluation.
  A shared, freshness-bounded app/daemon status source must account for
  remote deadlines, active releases, Curfew-off state, and cross-flavor
  enforcement ownership. When observation is unavailable, report that
  limitation instead of claiming the schedule prediction is live status.
  Test the actual CLI/MCP outputs against controlled persisted observations,
  then verify a signed installed build without another control command.
  No existing remote command or account schema needs to change; preserve
  current command state and the separate coordinator status path on rollback.
  The app now publishes a freshness-bounded, flavor-isolated, user-owned
  observation after its enforcement tick settles. The CLI and local MCP
  read that observation and say `unknown` when Curfew is off, another flavor
  owns lockout, or the observation is stale. The publisher coalesces stable
  one-second ticks and refreshes every 15 seconds; readers expire at 60
  seconds. Package regressions failed first for the missing reader APIs,
  then passed for the CLI JSON formatter, MCP handlers, and disarmed status.
  Adversarial review added failing-first coverage for a standby process
  clobbering the lock owner, degraded protection, and hours-based mode;
  maintenance pause now publishes unavailable status instead of leaving
  the prior snapshot fresh. A hosted app test was compiled headlessly;
  hosted CI and a signed installed read-only check
  remain before this item can be marked complete. Rollback removes only
  the advisory status mirror and readers; daemon enforcement and remote
  command state do not depend on it.
- [x] Pin both SwiftPM entry points to the immutable pre-1.0
      `curfew-protocols` 0.0.11 release. A Swift bridge test exercises the new
      one/all-device unlock scopes and a release-contract check rejects
      Xcode/SPM pin drift. Rollback of either consumer alone would make unlock
      consent incompatible; roll forward together or disable remote consent.
- [x] Keep every user-facing release surface in the `0.0.x` line. The Xcode
      targets and Homebrew cask now agree on `0.0.1`, with a release-contract
      regression preventing an accidental `1.x` or minor-version jump.
- [-] Enroll macOS devices through browser OAuth, mandatory server-side AAL2,
  generated first-party scopes, ES256 device proof, and separate Recovery
  Key acknowledgement or restore. Passkey-first and configurable Apple
  account behavior are reflected in the product copy. A single compile-time
  endpoint set now keeps the app, OAuth exchange, sync transport, account
  portal, MCP resource, daemon JWKS trust, and account-key Keychain namespace
  together for staging or production. The Dev app's Debug configuration
  selects staging by default, including every embedded tool, so an installed
  development build cannot silently target the unresolved production hosts.
  Staging remains restricted to the Debug app and its own helper label plus
  user/root state paths; Release rejects the staging flag. Native
  authorization now preserves the user's normal browser session instead of
  forcing an ephemeral one, so an existing account and its passkey provider
  remain available during enrollment. The app now owns a claimed HTTPS OAuth
  callback through Associated Domains. The account service publishes both
  the `webcredentials` association required by AuthenticationServices and
  the narrow universal link used when the user finishes a copied
  authorization URL in another browser profile; a public client ID and
  private-use scheme are not treated as proof that the caller is Curfew.
  Native authorization also uses the concrete Settings window that
  initiated enrollment, retains it for the authorization lifetime, and
  fails immediately when no attached window exists instead of fabricating
  an invalid presentation anchor and leaving a spinner running. It uses the
  current callback-based AuthenticationServices initializer rather than the
  deprecated callback-scheme initializer. Controller and service
  single-flight guards prevent repeated activation from replacing an active
  system session or orphaning its completion. While that session is live,
  Settings exposes its exact PKCE- and state-protected authorization URL so a user can copy it
  into the browser profile that actually stores their passkey instead of
  being trapped in macOS's default profile. The URL disappears as soon as
  browser authorization ends, before device enrollment begins, and its temporary pasteboard value is removed
  unless the user has since copied something else. Claimed HTTPS callbacks
  from an ordinary browser tab are routed into only the active transaction
  after exact origin, callback-path, and one-time-state validation; the former
  custom scheme is rejected. AppKit delivers a claimed HTTPS link from an
  external browser as a web-browsing user activity, so the delegate now
  forwards that activity's URL into the same one-time router. SwiftUI may
  instead deliver the link to a scene's URL handler, so each app scene also
  forwards URLs to that router. The older URL-open delegate remains for
  URL-open delivery. The router checks the effective HTTPS port as well as
  host, path, and state. This fixes a copied-link sign-in that could finish
  in the browser while Settings waited forever. A signed Studio build passes
  local build checks; the real browser callback and device enrollment still
  need runtime verification.
  If the activity path regresses, the copied-link option can be disabled
  without weakening callback validation or the system sign-in session.
  If the browser reaches the HTTPS callback
  instead of returning to Curfew, Settings offers Cancel sign-in so the
  user can start a fresh authorization without quitting the app. Cancelling
  stops the active browser session, rejects any in-flight token result,
  clears the temporary sign-in link, and re-enables sign-in. The enrollment
  UI now keeps
  browser authorization and device enrollment as separate states: once the
  browser callback succeeds, Settings reports that it is connecting the Mac;
  token exchange or local credential failure is
  reported as a native connection failure, never as a failed passkey or
  unfinished browser sign-in. If the first device connection fails before
  registration, Curfew keeps a small authorized-connection checkpoint and
  offers a retry after relaunch without repeating browser sign-in. It reads
  the current OAuth credentials from Keychain rather than copying tokens
  into that checkpoint; an unreadable credential stops enrollment.
  Expired access tokens are refreshed even on this first registration path.
  If the saved OAuth credential is missing or the server rejects its
  refresh, Curfew clears only that pre-registration authorization marker
  and offers a fresh sign-in instead of trapping the user in retries.
  A later device-registration or recovery checkpoint takes precedence and
  is never discarded by that escape path. Actual Keychain read failures
  still leave the saved connection unavailable rather than inventing an
  empty account.
  For these later checkpoints, a rejected or missing refresh credential
  offers a separate same-account sign-in. The new token is staged until
  UserInfo confirms the original account from the coordinator-accepted
  token or registration receipt. A different account leaves saved keys,
  Recovery Key, checkpoint, and old credentials untouched. A legacy
  pre-receipt checkpoint without an account identity fails closed and
  asks for support. This avoids registering an old device under a new
  account while still making recoverable sign-in failures actionable.
  Cancellation after a same-account OAuth grant is written now restores
  the checkpoint's prior client ID and token pair before another attempt.
  This prevents the UI from requiring reauthorization while Keychain
  silently holds the cancelled grant. No wire format or release identity
  changes. A failed intermediate Keychain write restores the original token
  pair; if rollback itself fails, the access token is cleared and Settings
  reports storage unavailable instead of suggesting another sign-in.
  On relaunch, an unfinished device registration with either OAuth token
  missing explicitly requires same-account sign-in instead of presenting
  a normal retry. The storage warning now avoids claiming the saved account
  is unchanged when a Keychain rollback could have failed; local schedule
  and enforcement remain independent of that account credential state.
  An enrolled Mac now publishes signed device status from confirmed account
  polls while the first local schedule is still unset. This keeps the
  account's online indicator and remote-command eligibility aligned with
  the running app without starting local enforcement early. Once setup is
  complete, the existing 1 Hz enforcement tick owns status heartbeats.
  A running enrolled Mac must also keep the bounded account heartbeat when
  Curfew is disarmed: its display clock continues without local lockout
  effects, and the outbound report marks enforcement state unknown rather
  than claiming that a scheduled lock is active. Without this path the
  coordinator marks a still-running Mac offline after two minutes. The
  status report does not arm Curfew or prove a remote lock can be enforced.
  Rollback is the previous signed app; the coordinator will again age out
  a disarmed Mac until it resumes authenticated status publication.
  A Mac that has already completed enrollment can now renew rejected OAuth
  credentials against its saved account identity without registering a new
  device or rotating its Recovery Key. Settings offers this same-account
  sign-in only when saved credentials need renewal, even if the old ready
  marker disappeared; a revoked device instead directs the user to check
  account access. Settings warns when the privileged helper is absent or
  its root-owned heartbeat is stale, or Studio Dev must yield to a live
  higher-priority Curfew app, so sign-in alone is not presented as remote
  lock readiness. Reconnect is single-flight, leaving an in-progress
  browser session cancellable after rapid taps. The signed Studio
  Dev installation previously produced live authenticated status, helper
  registration, and an applied coordinator receipt. The latest signed
  update is installed but its authenticated helper connection and current
  Codex OAuth session are not working; see the acceptance ledger above.
  A witnessed physical lockout was completed through Codex staging on
  2026-10-13; phone-side assistant execution and remote unlock remain open.
  Unit tests, launchd state, and a receipt alone cannot establish those
  outcomes. See
  `Documentation/remote-mcp-acceptance.md`. Rollback is
  the previous app build while preserving the existing device enrollment;
  do not delete its Recovery Key or device record to force another sign-in.
  Roll back this polling-triggered heartbeat if it causes unexpected status
  traffic; the account page would again show an unscheduled Mac offline.
  Rollback is the previous app build, but damaged Keychain state still needs
  repair before retrying enrollment.
  New pre-receipt checkpoints with opaque access tokens now obtain the
  coordinator-verified UserInfo subject before saving the registration
  request, so a failed registration can still offer identity-bound
  reauthorization. If UserInfo is unavailable, the authorized-connection
  marker remains retryable rather than saving an unanchored device
  checkpoint. The extra request affects only tokens without a usable
  subject hint; rollback must not discard an already saved checkpoint.
  When the coordinator already holds a different recovery envelope,
  Curfew retains the registered-device receipt and account identity in a
  separate existing-key checkpoint, without retaining the newly generated
  Recovery Key. An expired credential during existing-key restoration
  offers the same identity-bound sign-in, then returns to the Recovery Key
  form; an incorrect key still stays at that form. This checkpoint must
  survive relaunch and must not be replaced by the display-only record.
  Before device registration, Curfew persists
  the exact OAuth-bound request inputs, Recovery Key, and encrypted envelope;
  it adds the authenticated receipt before finalization. Ambiguous registration,
  expired-token, upload-failure, and relaunch paths resume that checkpoint
  once at a time without another OAuth or passkey ceremony while the saved
  credential remains valid; an unrecoverable credential requires the
  same-account sign-in above. The app keeps
  the receipt-backed checkpoint while it shows the generated Recovery Key,
  rather than replacing it with the older display-only record (which lost
  the receipt and blocked confirmation),
  offers Copy and Save-to-File actions so the user need not transcribe it,
  and uploads the encrypted envelope only after the user selects “I saved
  the Recovery Key.” The clipboard is cleared after one minute if its
  contents have not changed; an exported plaintext file is created with
  owner-only permissions. Neither action is proof that the user retained
  the key. Curfew cannot report ready before the coordinator accepts the
  envelope. An incorrect Curfew Recovery Key leaves the Mac at the same
  recovery-entry step with a retry message instead of starting sign-in
  again. These local state-transition tests do not replace signed-device
  staging proof; rollback should preserve saved checkpoints and Keychain
  credentials so a completed browser grant is not discarded. Reverting
  the same-account retry UI without preserving these checkpoints would
  leave registered Macs at a dead-end if their refresh credential expires;
  release verification must exercise an expired grant and a wrong-account
  attempt on a signed Studio build before claiming remote enrollment works.
  It must also exercise an opaque-token registration failure and same-account
  recovery, because local tests cannot prove coordinator availability.
  Coordinator acceptance is checkpointed as a durable completed-enrollment
  mirror before the recovery setup is removed. That marker remains until an
  explicit account reset, and a newer marker takes precedence over stale
  settings, so a process exit or settings-write failure cannot silently
  return the Mac to an unenrolled or older enrollment state.
  A Keychain read error or corrupt local enrollment checkpoint now leaves
  Settings in a distinct saved-connection warning state instead of
  pretending the account is empty. New sign-in is refused while that state
  is unreadable, preventing replacement of an unfinished enrollment. The
  user can retry a read without deleting keys or changing saved settings;
  a successful read resumes the exact saved step. This does not stop an
  independently running sync connection or claim remote control is off.
  Persistent corruption needs support-led recovery; rollback must preserve
  the fail-closed sign-in policy rather than restoring the old `try?`
  fallback.
  A destructive uninstall erases the entire flavor-specific account and
  Docket OAuth Keychain services, including this durable marker, OAuth
  credentials, device identity, and dynamically named private keys, so
  enrollment cannot resurrect after reinstall and the development app
  cannot clear production. Curfew terminates after presenting the cleanup
  result so its live settings model cannot recreate deleted enrollment.
  Production uninstall also removes the older flavor-neutral coordinator
  assertion credential; Dev deliberately preserves that production-owned
  item until it can be retired or migrated to a flavor-specific service.
  After enrollment, Settings observes the live account-sync engine instead
  of treating saved enrollment as proof of a working connection. It explains
  connecting, encrypted-waiting, synchronized, offline, and rejected states in
  plain language, keeps local-schedule protection explicit during failures,
  and directs assistant/device permission changes to the web account.
  A read-only remote-command poll cannot claim queued encrypted changes were
  saved, including after an offline or rejected connection recovers. The
  connection is healthy only after account-state, direct-unlock, and any
  attempted status-publication work succeed. Network failures are shown as
  reconnecting; missing, revoked, or rejected credentials remain an
  account-access error that requires sign-in. Out-of-order status responses
  cannot overwrite the health of the newest published status, and an old
  polling session cannot report into a newly reconnected account session.
  Accessibility trust is also re-polled whenever Curfew becomes active,
  so the Today warning clears after the user grants access in System
  Settings even when Curfew's enforcement timer is off.
  Settings now leads with the account path used for phone-based remote
  control and labels the separate desktop-only assistant integration in
  plain language. Its copy matches the shipped local tool boundary: an
  assistant may read explicitly listed data and request changes, but cannot
  grant an override, end an active lockout, or disable enforcement. It also
  states that reflection text is shared with the assistant when requested
  instead of incorrectly promising that it never leaves the Mac. Turning
  local AI access off now makes the standalone MCP server return no tools
  and refuse cached tool calls, so an existing Claude Desktop entry cannot
  keep reading data. The page also discloses that the separately controlled
  protected-work tool may postpone shutdown without approval while leaving
  the lockout itself intact.
  In-repo tests pass; live account recovery and staging proof remain
  external release gates.
  If Copy or Save fails, the Recovery Key remains visible and Curfew does
  not acknowledge it automatically. Rolling back the export controls must
  retain the existing saved-key acknowledgement and envelope checkpoint.
  Rolling back cancellation would restore the missed-callback spinner dead
  end; cancellation is safe only before device enrollment begins.
  Rollback may disable native enrollment, but must not restore the
  unregistered callback, guessed-window behavior, or concurrent sessions.
- [x] `just check` passes (format + lint + tests + Debug build).
- [x] `xcodebuild archive` succeeds unsigned locally.
- [x] `./curfew-ctl status` prints live state.
- [x] `./curfew-mcp` responds to `tools/list` over stdio.
- [ ] Paste test license → Pro features unlock; remove → re-gate.
- [ ] Lockout smoke test: set curfew 5 min ahead, observe overlay, recover via override.
- [ ] MCP smoke test: paste Claude Desktop config, run `curfew_status` from Claude.
- [x] Landing page links all resolve. Fixed `hypertext-studio/curfew` → `TheHypertextStudio/curfew` across README, Cask, landing, CONTRIBUTING, generate-appcast.
- [x] Marked the forward-looking PRD and Sparkle/appcast checklist steps so v0.1
      cannot be mistaken for a released sync/updater product; regression coverage
      lives in `scripts/release-entitlements.test.mjs`.
- [x] Make CI demo captures prove the named screen. The screenshot job now
      forwards unsigned build settings and propagates UI-test failures instead of
      uploading a green artifact after a failed test. A regression assertion
      requires the Settings image to contain the account panel. The existing
      `curfew-settings.png` artifact showed Today, and the first targeted hosted
      rerun found no window containing the account panel. Its accessibility tree
      confirmed that Today was the only Curfew window: the old AppKit responder
      selector did not open the SwiftUI Settings scene. Curfew now registers the
      active scene's `openSettings` action for Settings links. Requests made before
      scene appearance are coalesced and delivered when the action registers,
      including account setup and fixture launch, rather than silently dropped.
      Focused routing tests pass;
      hosted CI run `35947559952` passed after the deferred-opening change, and
      its exported `curfew-settings.png` visibly shows Integrations and the Curfew
      Account panel. This is unsigned fixture proof, not signed account-enrollment
      proof. Failure bundles contain
      only synthetic demo-fixture account state; the failure-only artifact can be
      removed if it adds unnecessary CI storage.
      Rollback must not restore the failure-masking `xcodebuild || true` path.
- [x] Corrected the signed-build guard to validate Xcode's resolved certificate
      identity. The prior guard inspected only the requested `CODE_SIGN_IDENTITY`
      label, allowing an ad-hoc `Curfew (Dev)` binary when the local development
      certificate was revoked. Unsigned CI/demo builds remain explicitly supported;
      interactive builds now fail with the recovery action before producing a TCC-
      unstable app. Rollback is the single build-phase predicate change.
- [x] Retire Node 20 GitHub Actions runtimes from Curfew CI and release workflows.
      Checkout, cache, artifact upload, and release actions now use their
      current Node 24-compatible release generations. Hosted CI verifies the
      workflows; no deprecation-only tests or scripts are maintained.
      Recheck upstream runtime support when deliberately upgrading these
      actions; reverting to the previous generations restores a runtime that
      GitHub has removed.
- [x] Updated the forward-looking PRD and release checklist to distinguish the
      shipping v0.1 WidgetKit, MCP, helper, and Sparkle scope from deferred CloudKit
      and Calendar work; regression coverage lives in `scripts/release-entitlements.test.mjs`.
- [ ] Complete every pending row in `Documentation/release-evidence/v0.1.0.md` against the published DMG.

## 19. UI simplification and visual acceptance

- [x] Replace Settings toolbar tabs with a task-based sidebar; retain stable
      accessibility destinations when category titles change.
- [x] Use native grouped forms, conditional durations, and disclosed technical
      setup. Show only build-enabled Plus benefits and connections.
- [x] Clarify readiness versus active enforcement; simplify setup, schedule,
      assistant consent, purchase, and shutdown copy.
- [x] Make assistant configuration copy feedback visible and registration status
      refresh immediately; route pending-request review to the main consent sheet.
      Interaction checks target the native checkbox and exact explanation text,
      and verify the selected Settings destination across repeated opens.
- [x] Isolate Debug review models from enforcement, shared queues, widgets,
      helper services, assistant configuration, and real settings/history.
- [x] Make disabled shared buttons visibly subdued and suppress press animation
      and scaling under Reduce Motion; preserve existing enabled/disabled rules.
- [x] Remove forced uppercase and letterspaced overlines from Settings, Journal,
      weekly activity, and calendar labels. Use ordinary case throughout.
- [x] Refine Settings with neutral surfaces, a compact aligned sidebar, and
      collapsed connection details; keep General actions visible at minimum size.
- [x] Remove duplicate helper attention copy so Setup remains visible in a
      minimum-size degraded General window; retain diagnostics behind disclosure.
- [x] Show assistant read access before enabling its connection.
- [x] Preserve native arrow-key Settings navigation and synchronize sidebar
      selection so repeated Manage AI Access actions return to Connections.
- [x] Replace the exhausted override entry button with an explicit allowance message.
- [x] Expose the warning timer container for direct, asserted captures without
      including unrelated desktop content. Preserve its countdown and behavior.
- [-] Verify the complete state inventory and capture actual windows in both
  appearances and sizes. See `ui-state-review.md`; user visual acceptance and
  signed-build/system checks remain independent gates.

- [x] Unify Settings and workspace color roles: warm gray surfaces, readable clay
      links, and coordinated filled controls. Keep sky controls on the shared palette.
      Appearance-resolved contrast and palette integration tests fail first and pass.

- [x] Correct selected-row contrast by preserving native selection foregrounds;
      use shared supporting-text colors in Settings. Consolidate remaining warning
      and static lockout palettes; prevent desktop bleed through the warning timer.
- [x] Add hostless background theme verification; twelve tests pass without an app
      host, window manipulation, or UI automation. Keep native accent assets aligned
      with filled-control tokens through a numerical integration check.
- [-] Visually accept the final unified palette and accessibility behavior.
  UI tests/captures and the full app-hosted suite remain deferred at the user's
  request to keep the desktop untouched; background Debug, lint, format and
  targeted tests pass. Release remains blocked by signing configuration.

- [x] Use shared contrast roles in setup and reflection forms; keep selected
      rating/mood labels and hold-progress text readable. Check input contrast over
      a worst-case white backdrop and preserve opaque fills under Reduce Transparency.

## Integration with current main (2026-10-10)

- [x] Include the 25 earlier commits as requested, preserving main's account,
      recovery, browser, protected-work, remote-command, and Studio Dev features.
      Shared source and package tests now live under `CurfewKit/`; protocol remains
      pinned to main's 0.0.11 contract. No cross-repository wire changes.
- [x] Bring account, presence, protected-work and browser Settings into the same
      grouped-form hierarchy. Keep camera privacy visible and technical controls in
      disclosures. Healthy and failure indicators consume shared semantic colors.
- [x] Connect authenticated daemon transport to the existing single policy/effects
      pipeline. Preserve protected-work holds, cancellation, independent signed remote
      authority, and Studio Dev shutdown suppression. Keep network discovery off the
      serial local-control queue. Derive peer identity from signed team and exact role;
      isolate Mach services and root persistence by build flavor.
- [x] Persist local wake-release tombstones; make completion retries idempotent.
      Retain the app's durable wake identity until acknowledgement, allowing terminal
      wake state to unlock presentation while failed completion retries. Keep the
      compatibility file heartbeat during helper upgrades. Local overrides retain
      durable authority. Corrupt local transport storage degrades that transport while
      independent enforcement continues and the damaged file remains intact.
- [-] Complete integrated background build, format and lint checks; run hosted
  unit/interaction/capture suites only on remote CI. Local launches and UI tests
  remain prohibited by the user's request. Remote CI UI checks are authorized.
- [-] Inspect and share remote screenshots of the integrated branch; obtain final
  visual feedback. Existing local captures predate this integration. Signed helper
  registration/authentication and real-system permission/enforcement acceptance
  still require a dedicated signed-build session, never this background session.

Operational impact: this merge includes package and authenticated-helper work,
not only color changes. No release, helper registration or system permission
mutation is part of verification. Roll back through reviewed commits; preserve
root release tombstones and existing account data when diagnosing an installation.

Authenticated liveness integration: after authenticated arming or a matching heartbeat, legacy heartbeat files cannot keep that window alive. Unmigrated legacy windows retain file fallback. `AuthenticatedDaemonControlTests` covers persistence and binding to the current window; signed transport verification remains a remote/system acceptance gate.

Remote CI follow-up: screenshot extraction preserves the original failed UI-test exit status before attempting export. Authenticated liveness accepts a still-active local source during delayed stronger remote-deadline delivery, without changing effective authority or accepting unknown IDs. Regression checks cover both cases.

Landing integration: restored the account navigation and Android coming-soon notice after the directory migration; removed stale claims that Plus sync is currently available. All 30 script/landing/release-policy tests pass and run in CI.

Fixture safety review: demo Settings uses an ephemeral account secret store and inert enrollment services; synthetic camera authorization cannot prompt TCC or open Camera Settings. Real account checkpoints, recovery keys, network enrollment, and camera access stay outside captures. ThemeConsistencyTests includes a fixture-wiring regression (14 theme/UI-source tests total). Assistant disclosure includes activity access.

Remote full-suite follow-up: package endpoints now derive app/widget service isolation from their bundle identity when app-only compilation flags cannot propagate into SwiftPM; standalone tools retain their explicit service flag. Setup tests inject Accessibility trust, consent-copy expectations use the approved shorter labels, and the browser uninstall test waits for actual enqueue under loaded CI.

Remote capture correction: fully fitting native forms may expose a scrollbar with zero range. Bottom captures now verify the lowest text/control bounds as well as scrollbar position, and accommodate native wheel direction; long clipped panes still fail. The initial remote General capture was visually inspected and shared inline; it is interim evidence until final-head recapture.

The independent `landing/` package owns Astro source and native Workers hosting. Root commands and `just landing` use that package directly; backend workspace setup does not publish the frontend.

Visual inspection found the isolated runner Dock overlapping Today’s primary action. Screenshot CI now hides and delays only its own Dock before capture; no local desktop preferences change. A workflow regression check protects this capture setup, and unobstructed recaptures are required.

Remote interaction follow-up: assistant-access checks include the disclosed activity scope. Browser mapping checks scroll the disclosure into view and assert its expanded state before editing. CI preserves interaction result bundles separately from capture results, so failed control queries include their accessibility tree and screenshots. No local UI execution is required.

Capture review also found that Connections state screenshots showed only the top account/browser sections while their asserted AI/calendar/sync content was below the viewport. Each affected state now includes a second bottom capture; top captures remain for context. Native disclosure interaction targets the leading arrow, consistent with the existing helper-details capture.

Remote visual review found black override-reason text on a dark input in light appearance. The override editor now binds the shared atmospheric foreground and contrast-tested input surface, matching reflection inputs. `ThemeConsistencyTests/overrideInputPalette` was observed failing first; existing input contrast tests cover both appearances and transparency modes. Override rules, cooldown, hold, and persistence stay unchanged. Recapture the affected override states before merge.

Full-resolution Today review found washed-out schedule labels over the bright sky/page fade. The hero now uses the shared atmospheric text scrim and supporting-text role, backed by the same contrast-tested surface as reflection/override inputs. `todayHeroPalette` was observed failing first; the existing white-backdrop checks establish at least 4.5:1 for both text roles. Recapture Today in both appearances and window sizes.

The shared sky text scrim also protects lockout status and recovery controls. Faint per-view text-opacity variants were replaced with the shared supporting-text role, including shutdown failure, cooldown, validation, and exhausted-budget messages. `lockoutAtmosphericPalette` was observed failing before implementation. This changes presentation only, with no enforcement or exception-policy change.

Remote browser interaction recording showed the destination disclosure inheriting its section identifier and not opening under automation. It now has a unique accessibility target and explicit transient expansion binding. `browserDisclosureAccessibility` was observed failing first; the interaction test verifies the actual mapping removal control appears and exercises removal. No stored setting or browser enforcement rule changes.

The browser disclosure uses the same labeled button pattern as Manual setup: the entire row opens it, it participates in keyboard navigation, and VoiceOver receives Expanded/Collapsed. This avoids native Form chevron-only hit areas. The source regression was observed failing for the button action and accessibility value before implementation.

The remote AX lookup demonstrated section-level identifier propagation overriding browser child identifiers. The retained panel identifier now belongs to its heading, leaving the disclosure, enforcement switch, and break action individually addressable. The regression checks require this header scope; remote interaction remains the acceptance gate.

### UI state consistency and meaningful consent

- [x] Today distinguishes a scheduled lock period from running protection. The
      first-run action opens setup instead of enabling an unreviewed schedule.
- [x] Completed setup opens a review with live on/off status and Done; missing
      Accessibility access has its actual repair action. Closing review never arms
      enforcement or resets settings.
- [x] Assistant consent previews configured extension duration or the requested
      weekday, lock/unlock times, day off, and existing schedule delay. Unavailable
      extensions, malformed proposals, resolved requests, and legacy overrides cannot
      be approved from the sheet. Existing application and approval rules remain.
- [x] Replace build-rejection jargon with an explanation of the failed verified
      connection. Protection warnings name the missing capability instead of claiming
      a scheduled lockout is currently running. An interrupted keyboard connection
      no longer offers an unrelated permission action when permission is present.
- [-] Recapture these revised states on the isolated runner and inspect them.
  Local UI tests and launches remain prohibited by the user. No new permissions,
  stored identifiers, wire formats, licensing, or enforcement deadlines change.
  Rollback is presentation-only; retain the existing state/application policies.
- [x] Browser settings separate the enabled preference from connection readiness,
      breaks, and active work. Default copy is plain language; diagnostic timestamps
      and component health move under Connection details. Existing setup, policy,
      break budgets, and browser controls remain unchanged.
- [x] Consent discloses pending schedule edits that approval cancels or replaces,
      including discarded weekdays and the restarted waiting period. A weaker change
      can wait beyond 24 hours while a lockout is active.
- [x] Hide stopped legacy iCloud/device status when account sync is enrolled.
- [x] Calendar refresh rechecks read access and clears inaccessible events;
      calendar overlap advice only suggests an extension when eligible. Read-only
      authorization checks do not request permission. The injected test provider and
      lazy event store let revoked-access checks run without real calendar access.
- [-] Remote captures now include off-during-scheduled-lock, completed setup review,
  revoked permission in setup review, and malformed assistant requests, across both
  appearances and sizes. Assertions must confirm each state before capture. Automatic
  shutdown availability copy points to the supported app without build jargon.
- [-] Remote image review found default workspace captures clipped by the runner's
  1024px display. Configure only the isolated runner from advertised display modes
  large enough for default windows. Captures now compare image and window dimensions
  and fail on clipping. This script refuses to run outside GitHub Actions; it must
  never change the user's display. Recapture the final matrix before acceptance.

### Account readiness consistency after main integration

- [-] Implement guarded background-protection reconnect for the legacy Studio Dev
  registration. The serialized replacement workflow now has seven hostless
  regressions, including cancellation and overlap. The cancellation failures
  were observed before correction; overlap characterizes the existing guard.
  It waits for unregister
  completion and never resumes producers after admission, registration, or XPC
  verification failure. A canceled run attempts replacement after removal but
  cannot resume producers; final activation is synchronous and nonthrowing.
  Strict deadline admission now validates the remote device binding and each
  local/control/shadow source, rejecting malformed or mixed control formats.
  The mixed-format bypass regression failed before the decoder correction.
  Trusted legacy inspection, producer-drain integration, and the signed-app
  reconnect action are implemented. Repair requires enforcement Off and blocks
  new arming throughout admission. Two manager regressions failed before the
  admission ordering and arming guards were corrected. The first installed
  attempt removed the obsolete registration, but macOS rejected replacement
  with error 1; installed-runtime acceptance remains open. Authorization now
  shares one exact-path read-only context across both fresh inspections and
  explains the request as Curfew, rather than prompting as authopen twice.
  Preserve all enrollment, deadlines, replay cursors, and receipts. This is not
  evidence that the installed helper has been repaired.

  Update: the user completed repair at 22:53 Pacific on October 12. The installed
  app reports Connected, launchd exposes the expected endpoint, and the daemon
  heartbeat advances. Native account renewal remains open. The installation
  action now waits for connection verification, removing the rapid action-label
  changes the user observed. Installed acceptance of this last UI change remains.

- [-] Publish observed enforcement rather than a disabled schedule prediction.
  Disarmed devices without an active durable deadline use the existing unknown
  protocol phase and null deadlines. The regression reproduced the false locked
  report before correction. Verify the installed report through Codex after
  background protection reconnects; no lock or unlock test is authorized.

- [-] Refresh the account device's enforcement snapshot on its 60-second
  heartbeat even when the phase is unchanged. The enrolled Studio Dev Mac was
  online through routing while Codex retained an older status report. The
  publication ledger suppressed timestamps as duplicate metadata after the
  first acknowledgement. It now permits a due heartbeat while still coalescing
  in-flight and early duplicates; the regression failed before the fix. This
  changes no command, lockout, credential, or wire shape. Verify a fresh report
  from the installed signed update through read-only Codex listing before
  marking installed acceptance complete. Rollback reverts the ledger condition.

- [-] Review contradictory account and protection states. Remote locks require both a fresh daemon heartbeat and an authenticated ready connection, while Studio Dev still yields to a live higher-priority Curfew owner. Settings refreshes signed status on opening, activation, and the existing heartbeat interval. Pending approval opens the macOS approval pane; installed connection failures route to General; installation is offered only when needed. Account messages describe an unchanged schedule instead of claiming protection is active.

- [-] Arm enforcement on ordinary signed Studio Dev launches. The authorized
  staging MCP command on 2026-10-13 returned an applied daemon receipt, but the
  next native report was working with no lockout: StudioDev compiles with
  `DEBUG`, so the app launched its display-only timer without the developer
  opt-in environment variable. The verified Studio Dev bundle now follows
  Release's armed launch policy; personal Debug remains opt-in and genuinely
  loaded XCTest hosts remain disarmed. Demo-fixture and environment-only test
  markers cannot disarm Studio Dev or spoof its identity. The shared test-host
  predicate also requires a loaded XCTest runtime for both signed Studio Dev
  and Release, so spoofed environment markers cannot skip the event tap and
  other enforcement effects.
  `StudioDevLaunchBehaviorTests` and the existing Debug/Release tests cover
  those boundaries; the new assertions failed before the correction. The
  company-signed update is installed and its launch audit now records
  `enforcementArmed: true` with health `active`. A separately authorized
  physical lock was subsequently observed through Codex staging; see the
  acceptance ledger. Phone execution, remote unlock, and downloadable
  production acceptance remain open.
  No wire, account, command, or deadline format changes are involved. Rollback
  is the launch-policy change; do not replay the expired command.

- [x] Keep the morning reflection interactive while enforcement ticks. The
      signed Studio Dev app exposed a one-second full-screen refresh that reset
      typing and made buttons difficult to click: its overlay coordinator replaced
      the `NSHostingView` and raised the window on every tick. The first installed
      correction stopped remounting, but typing still failed because a plain
      borderless `NSWindow` cannot become key. Existing windows now retain SwiftUI
      state, and the daybreak window is key-eligible; only a changed display frame
      or hidden window needs AppKit work. Both `DaybreakOverlayReconciliationTests`
      regressions were added failing-first. The signed update was installed on
      Studio Dev Mac, and the owner confirmed that typing and both form buttons
      work without resetting. No reflection answers, schedule, remote command,
      or wire data are migrated; rollback is the daybreak-window change.

Hostless coverage: `PrivilegedHelperManagerTests.remoteReadinessRequiresAuthenticatedConnection` rejects unavailable, unauthorized, stale, and failed registration despite a fresh heartbeat file. `PresentationStateTests` checks recovery routing and copy. The new assertions failed before the fix; CI retains full app behavior and screenshot checks. No local UI execution or app launch. This changes readiness presentation and recovery routing, not enforcement rules, persisted identifiers, or the wire format. Rollback is the readiness/copy change; signed helper and real macOS approval verification remain separate.

Account rejection copy now distinguishes expired sign-in, explicit server access denial, and local remote-update failures. A version without background protection explains availability without directing to a hidden General section. `AccountStatusPresentationTests` exercises actual status-to-copy resolution in the hostless suite; both regressions failed before correction. The existing sync status enum is extracted unchanged for hostless coverage, with no identifier or wire changes.

Final recovery-copy review: Today’s off state describes following the local schedule without promising that independent remote controls cannot lock the Mac. Uninstall failure uses the product action as its heading, with specific diagnostics retained. Unavailable remote locks offer Get Curfew using the shared production website origin rather than a duplicated URL. `PresentationStateTests.offAndRecoveryCopy` failed first; the unavailable-feature screenshot asserts its website action. Enforcement, uninstall order, and account behavior are unchanged.

- [-] Verify the native menu-bar popover on the isolated runner: shared atmospheric
  contrast tokens, state-specific setup action, accessible live status, and actual
  popover captures in both appearances. Visual feedback remains pending.

- [x] Hide the menu extension action when Curfew is off, including scheduled
      warning states; regression observed failing first and isolated UI fixture added.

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

The preflight uses ten independent XCTest methods, one per state family. A failure
in one state does not prevent the other families from being exercised; each still
asserts its own screen and state before attaching an image.

- [x] Reject exhausted AI extension grants in both manual and automatic approval.
      Both actual-model regression cases failed on remote run 38114876113 before
      implementation. Granting minutes now requires successful tracker consumption;
      rejection refreshes the displayed allowance and records a denied extension.
      Consent explains the weekly limit and disables approval; remote verification
      of the final guard and its four visual captures remains required before merge.

- [x] Keep full marketing captures aligned with current protection, repair,
      reflection and Calendar states. Seed healthy Settings independently of the
      host helper and assert zero weekly budgets through native controls. Dedicated
      degraded-state captures remain required; test-only changes do not alter the app.

- [x] Support an explicitly selected, isolated Settings capture without repeating
      unrelated app checks. Keep focused output distinct from full CI acceptance and
      reject unknown test selectors before a build starts. Keep the existing
      unsigned capture-step contract unchanged.

## Website visual identity release

- [x] Group current legal headings and publication/effective metadata, keep the
      update notice concise, and label archived privacy-table values on narrow
      screens without changing archived policy prose.

- [x] Bring the Curfew landing, legal pages, Download, and Support onto one
      token-based, responsive light/dark design shell in the current Astro site.
      Preserve the existing policy text and Mintlify integration.
- [x] Remove the standalone MCP fixture from marketing. The connection diagram
      and copy identify Claude, ChatGPT, and Codex without claiming a captured
      conversation.
- [ ] Add a real assistant-host conversation capture after an actual Curfew tool
      interaction is available and reviewed.
- [ ] Confirm account route ownership and the full hosted sign-in/recovery flow
      before presenting the account UI as a production-ready entry point.
- [x] Use the configured canonical production account portal in the marketing
      fallback and its trusted destinations; reject the retired portal and preserve
      same-origin failure, request protections, and staging account delegation.
- [-] Replace broken marketing guide links with published Mintlify destinations
  and add the missing installation, schedule, exception, and account guides.
  Accept hosted Mintlify publication and landing links through the selected
  frontend. Keep the old first-party HTML guide for existing bookmarks until the
  Mintlify subpath proxy is accepted.

- [x] Use the same native hosting configuration for local website preview and
      Workers deployment, with Mintlify enabled in staging and an explicit local HTML
      guide mode for the existing browser fixture.
- [x] Retire Pages publication, preview and middleware compilation. Retain ordinary
      static artifacts and package genuine signed feeds through native Workers builds;
      preserve account, licensing, sync and native release ownership.

## 19. User-facing documentation and Plus launch

- [x] Replace Mintlify developer guides with setup, daily-use, Plus, integration,
      and recovery help. Preserve `/licensing`, `/mcp-guide`, and `/cli` bookmarks.
- [x] Explain activation in Settings → About, confirmation-page key delivery,
      offline/subscription access, deactivation versus cancellation, and support.
- [x] Correct purchase-confirmation help and errors; a failed key fetch must not
      claim that payment succeeded or that the key is in a receipt email.
- [x] Add failing-first documentation regression coverage in
      `scripts/user-docs.test.mjs` for user journeys, local links, activation,
      recovery, assistant privacy, and upcoming-feature availability.
- [x] Audit all 15 guides and purchase-confirmation copy for self-narration,
      redundant explanations, and unnecessary comparisons. Keep direct product
      facts, instructions, and consequential limits; add an editorial regression.
- [ ] Complete the signed-release, provider, visual, commercial-policy, and
      hosted-site acceptance rows in `Documentation/user-docs-launch.md` before
      publishing Plus launch claims. Source content and local checks are not
      acceptance of a working purchase or enabled CloudKit/Calendar features.
- [ ] Reconcile the app's email-key hint and historical privacy/terms copy with
      actual delivery, network activity, and owner-reviewed launch terms.

## Domain migration to thecurfew.app

- [x] Document protected owner-testing phases, Apple-first authenticator/recovery bootstrap, private policy input/expiry, socket and write deadlines, retained cf D1 migration history and isolated staging rehearsal.

- [-] Centralize environment configuration, remove protocol hostname constants, adopt pinned cf, derive native/web/service endpoints, and retire old traffic. See `domain-migration.md`.
- [ ] Complete authenticated provider preflight, account recovery audit, signed release, backups, coordinated production cutover and live acceptance. Local changes do not establish deployment.

- [x] Bind signed candidate provenance to the shared endpoint manifest and retain the newer release credential cleanup and unsigned quality checks.
- [x] Support explicit local-build publication with retained test logs, exact
      signed/notarized bytes, unchanged native source and actual staging acceptance;
      keep local provenance separate from hosted runs and preserve all owner gates.
- [x] Activate installer availability across the homepage and download page
      only with an accepted release, preserve the Plus hold, and verify actual
      customer download bytes against the signed candidate.
- [x] Align migration and release instructions with canonical account entry,
      Worker-only website publication, hosted/local provenance and retained-data
      rollback; keep website fixes separate from app, service and purchase activation.
- [x] Inventory Cloudflare access through the pinned CLI using existing CI credentials without changing infrastructure or printing secret values.

- [x] Document the Email Sending CLI exception, readiness validation before production mutations, and the cf Durable Object rollback constraint in the domain migration runbook.

- [x] Keep the public policy announcement below the navigation at wide and narrow widths; keep current policy copy focused on user choices, rights, sharing, and retention. Version changed stylesheets by their content so normal reloads receive the correction.

## 20. Plus activation and purchase restoration

- [x] Publish live subscription eligibility when its signed deadline passes,
      including display-clock, app-activation and wake reevaluation. Retain the
      verified key for restoration, reconcile Plus modules once per transition,
      and keep free scheduling independent of licensing.
- [x] Bind activation success to the eligible purchase without cancelling restore
      work or hiding its result/errors. Reevaluate same-key load and activation
      immediately, and preserve renewal purchase-identity checks.
- [ ] Observe paid expiry, accurate status and restoration on the final signed
      candidate, with unchanged system time and preserved local app data.

- [-] End checkout with **Activate in Curfew**, verify and save the signed key,
  and show the result in Settings → About. Keep manual key entry available.
- [-] Offer **Restore Purchase…** using proof at the purchase inbox, bounded
  requests, short-lived links, current subscription keys, and safe retries.
- [x] Reject unpaid completed checkouts. Backfill old paid purchases by resending
      their already processed, signed Stripe event without replacing the key.
- [x] Reject other product payments; restore renewed/canceled subscriptions and
      legacy lifetime keys. Preserve fresh activations during background refresh
      and prevent canceled restore requests from closing a subsequent sheet.
- [x] Render opt-in, sender-restricted recovery configuration for the existing
      issuer deployment; keep recovery disabled until provider setup is selected.
- [x] Repair historical paid periods through signed invoice replay, decode UTF-8
      legacy inboxes, and select immutable periods during concurrent delivery.
      Cancel queued native activation before making a redemption request.
- [x] Pair development activation and subscription refresh with the fixed staging
      issuer; production continues to use its fixed production issuer.
- [x] Replace the unreliable manual-key disclosure with an accessible button
      and identify its text field; hosted UI test passes at `8399b8a4`.
- [x] Host purchase acceptance on the existing website staging Worker at its
      dedicated hostname; deploy a checksum-verified static artifact without
      transferring package or Cloudflare credentials.
- [x] Identify the retained staging signer through public-only health metadata
      and verify the actual paid sandbox envelope against it. Pin development
      builds to that signer; keep production trust fixed to its original key.
- [x] Select license trust, issuer and URL scheme from build identity, ignoring
      inherited helper flavor overrides in the production app.
- [x] Deploy restricted staging restore email and verify actual inbox delivery
      with SPF, DKIM and DMARC passing. Native restoration remains pending.
- [x] Verify the real Stripe test-mode checkout, inbox restoration and native
      Debug activation, including an inactive cold launch and saved entitlement
      after normal relaunch.
- [x] Verify owner-clicked activation and retained entitlement in the exact
      signed Studio Dev candidate, using its existing signing profile.
- [x] Verify signed native restoration from its real inbox link. The owner-clicked
      handoff shows active, verified lifetime access in the exact candidate.
- [-] Configure the GitHub production release path. Known team/account IDs are
  saved; the authenticated Studio notarization issuer is now configured.
  Approved dedicated Apple signing/notarization credentials are configured;
  Release app/widget/verifier now use the verified Studio team. Deployment-token
  setup, Sparkle pair verification and the Workers appcast path remain.
- [x] Derive the Release updater public key from its retained signing seed,
      verify the exported app embeds it, and sign the appcast before publishing
      the DMG. Production-secret execution and website publication remain pending.
- [x] Save and verify the required Curfew SKU metadata on both existing live
      Stripe payment links before the issuer's strict paid-checkout guard ships.
- [x] Configure the owner-approved Pages-only production publication credential
      in Curfew Actions; verify account status and access to the existing project.
- [ ] Verify the existing Stripe Test mode resources, webhook and staging-only
      storage before further purchase acceptance. Keep shared settings untouched;
      an additional general sandbox is optional for this existing integration.
      Deploy the locally tested expected-mode guard only after the intended
      provider bindings are reviewed. Live Stripe changes and production
      purchase-service publication require explicit owner direction.
- [x] Add local webhook/configuration rejection for wrong-mode signed events,
      replay/backfill, malformed flags and missing mode configuration before KV
      access. Staging Worker Build passes at `e6fc60c9`; runtime mode read-back
      and webhook acceptance remain pending.
- [x] Add a read-only, sanitized Stripe-mode health field for runtime staging
      verification without exposing credentials or purchase data. Ten mode/signer
      cases fail first and pass locally; hold the diagnostic push for review.
- [x] Isolate the lifecycle reconciliation fixture's license store from the real
      saved sandbox purchase; retain its free-to-Plus assertions.
- [ ] Ship the verified client/service/site together, then update published help
      to the new flow. Keep the public sale gate closed until purchase acceptance.
      `Documentation/plus-activation.md` records boundaries and remaining proof.

## Plus activation deployment integration

- [x] Enable Hardened Runtime for both Release executables, including the widget,
      and guard the configuration before submitting a notarized candidate.
- [x] Compare signed capabilities with resolved Studio Keychain identifiers and
      explicitly declare existing read-only file selection, rejecting capability drift.

- [x] Derive activation and renewal origins from the installed build's deployment
      profile and preserve retired-host denial and deployment health identity.
- [x] Include the restricted restore sender, matching portal, isolated rate limits,
      and explicit payment mode in the native license deployment configuration.
- [x] Generate the local license tooling sender, email allowlist and purchase
      portal from the local deployment manifest, and reject committed drift in CI.
- [x] Derive the restore-email sender and its restricted allowlist from the
      selected canonical configuration, keeping production on thecurfew.app and
      staging on its isolated sender. Verify both modes without sending email or
      changing live billing.
- [-] Validate the integrated app and website candidate, then complete signed
  distribution and hosted purchase/restore acceptance before advertising the flow.

- [x] Retain separate production/staging website artifacts and verify purchase
      issuer/scheme pairing before staging deployment and production publication,
      rejecting retired callbacks on checkout, restoration, or both pages.
- [x] Validate restore portals against the issuer's deployment profile and pair
      local purchase pages with the native development app's retained staging issuer.
- [x] Pin the purchase environment in local website deployment commands and reject
      mismatched checkout or restore pages before invoking provider build/deploy. Pin
      the provider asset directory to the same verified output.
- [-] Consolidate staging website, account access, sync, and licensing under
  `staging.thecurfew.app` and its separate account, sync, and license hosts.
  Retain staging data and internal-access restrictions, enroll passkeys for the
  new portal through normal recovery, reconnect the same Mac and assistants,
  and accept Sandbox purchase recovery before retiring old authenticated hosts.
  Refresh native signing provenance after the shared endpoint manifest changes.
  Keep current-domain credential fixtures distinct from obsolete grants, and
  cover reconnecting the existing Mac with its owner and encryption keys intact.
  Clear its sign-in requirement only after same-account authentication and the
  ready checkpoint are saved; keep cancellation and rejection recoverable.
- [x] Serve the modern staging site and purchase pages from the canonical host,
      redirect old purchase links with their fragments intact, keep account home
      navigation in staging, and disable obsolete pinned-preview publishers.
- [x] Use the purchase website for native purchase entry and checkout
      confirmation. Reject test credentials in the legacy production bootstrap
      before any provider access.

### Consolidated development app

- [x] Install the current canonical Curfew Dev with one authenticated helper,
      retaining settings, account connectivity, assistant consent, purchase and
      existing history. Verify the native activation route on the signed upgrade.

- [-] Ship one Studio-signed Curfew Dev alongside production Curfew. Use the
  canonical `.dev` app/widget IDs and only Debug/Release configurations. Preserve
  the installed development preferences, history, enrollment, Keychain access
  group, App Group, active deadlines and update trust through
  explicit compatibility identities. Keep dormant personal-development data
  untouched. Replace the old installed wrapper only after a signed build and
  data-preservation check; retire obsolete Apple IDs after acceptance.

- [-] Make background protection discoverable in Settings: name its destination
  Protection and expose removal outside collapsed technical details. Native UI
  checks read the text value exposed by macOS. Unsigned demo sessions retain
  the browser panel for interaction coverage; installed Dev builds hide it. Preserve
  the existing authenticated removal and active-deadline safeguards.

- [-] Refresh embedded helpers on every incremental app build and use the
  canonical development helper registration. Retire the old helper through
  authenticated removal; preserve its existing deadline and command-state paths.

- [-] Keep the home page focused on the product, with policy changes on policy
  pages and accessible footer links. Preserve fragment destinations through late
  webfont loading in every supported browser.
- [-] Pair staging purchase activation with the canonical Curfew Dev URL scheme
  and maintain its purchase-page configuration in checked TypeScript.

### Public help

- [x] Explain account sign-in methods, recovery-code replacement, connected
      assistants, account downloads and deletion using the account panel's controls.
      Distinguish hosted deletion from local data and subscription cancellation.

- [x] Explain one-click checkout activation, receipt-email restoration and manual-key recovery in the licensing guide. Keep planned features and purchase availability explicit, and use the product support address.
- [x] Align activation and restore help with the release controls and link to the
      public download and restore entry points. Keep installer and Plus availability
      notices until the cutover owner verifies publication; exclude draft release
      assets and private checkout links from public help.
- [-] Keep installation help independent of release availability by directing
  readers to the canonical download page; preserve the separate Plus hold and
  verify the approved guide on Mintlify and the first-party documentation route.
- [-] Match documentation typography, accents and surfaces to the homepage
  tokens using local licensed fonts, separate body/heading configuration, mounted
  font URLs on the retained documentation host and accessible shared button
  colors; verify
  the served fonts and light/dark
  rendering on the provider and first-party documentation routes.

- [-] Preserve configured minutes inside spring-forward gaps. Resolve wall clocks with explicit calendar matching so a nonexistent 02:30 becomes 03:30, while ordinary clocks, saved day offsets, repeated-hour policy and elapsed extensions keep their existing semantics. The existing native schedule-gap regression reproduces the discarded minute before the correction.
- [-] Expose the Sunrise request status as its own accessibility element with an explicit label, separate from the adjacent explanation. Native UI verification finds the identified element without assuming a StaticText role, then requires the exact state and hittability without enabling wake.

- [-] Bridge sandboxed companion preference containers using bounded private presentation slots, validated host-side ScreenSaverDefaults caching and nonce-only distributed receipts. Keep exported images stable across occurrence/readback updates, reject symlinks and oversized data, preserve retry after a rejected file write, and verify actual host readback before handoff integration.

- [-] Integrate the native rest-to-screensaver handoff: preserve forms and retained
  display hosts, cancel on input, require a fresh full-screen companion receipt,
  and refresh time plus restriction authority before returning. Cancellable effect
  and receipt contracts cover the source path; actual transitions, authentication,
  assistive technology and final global accessibility acceptance remain open.

- [-] Verify repeated handoff and Sunrise teardown across actual lifecycle changes.
  Source regressions cover consumed engine returns, morning dismissal without
  reacquisition, helper acceptance invalidation and offline companion appearance.
  Full-screen, authentication, physical wake and final accessibility acceptance
  remain required before delivery.

- [-] Name the workspace, navigation and selected destination accessibility regions
  while retaining their child controls. The native global rest audit exposes
  unnamed covered workspace containers; explicit region names improve navigation
  independently of modal focus. Final global audit and focus/restoration
  verification remain required; do not hide covered content to clear findings.

- [-] Verify the unobscured workspace separately from the global rest audit,
  and exercise keyboard navigation after dismissing the actual morning form.
  Distinguish background pixel sampling from independent workspace defects
  before choosing a modal accessibility correction. These native checks retain
  the original audit types and failure handling.

- [-] Keep CI formatting deterministic with the source-baseline SwiftFormat
  version and a verified official release archive. Preserve the full formatting
  check instead of disabling rules or reformatting unrelated enforcement code
  when Homebrew advances independently.

- [x] Reconcile native rest hosts immediately when a reflection is saved or
      skipped, including while enforcement is disarmed. Retain the rest host when
      another restriction or unfinished evening still requires it; do not wait for
      an enforcement tick to restore the workspace.

- [x] Review the streak footer in light and dark workspace renders at the native
      window dimensions, retaining the unobscured native contrast gate. The renderer
      is offscreen and never presents a desktop window.

- [x] Name the actual native hosting and split-column containers, not additional
      nested SwiftUI groups. Preserve native controls and use primary text ink for
      the small streak caption identified by the unobscured native contrast audit.
      Keep the separate global rest and uncovered-workspace audits unchanged.

- [x] Keep Rest Screen UI and accessibility audits robust: preserve visual
      states across app activation, ignore non-app TouchBar/container groups and
      occluded background window contrast in modal rest scenes, and attach test
      screenshots via XCTAttachment rather than direct disk writes.

### Signed installer acceptance

- [-] Exercise the retained signed candidate on an isolated macOS 26 host. Verify
  its release-tag and artifact origin, signatures and configuration before a
  fresh installation; inspect real setup screens, explicit schedule choice and
  the Accessibility gate without demo fixtures. Keep
  first-launch evidence separate from permissions, enforcement and update checks.

### Updater release notes

- [-] Publish versioned release notes at the address embedded in the signed
  updater feed. Reuse the retained website’s branded shell, preserve the signed
  candidate and source website, and keep Plus unavailable. Refuse publication
  without notes for the candidate version; verify the actual notes page after
  deployment alongside the installer and feed.
- [x] Write the 0.0.23 notes and document the structure for release notes in
      `RELEASE.md`. Add the release date before tagging.
- [x] Publish a GitHub Release with the retained DMG, appcast and manifest when a
      signed candidate succeeds (`publish-release.yml`). The site feed, Sparkle
      updates and Homebrew keep waiting for activation evidence.
- [ ] Automate the Homebrew tap bump. Its updater needs a manual dispatch, and a
      cross-repository token is the missing piece.
- [x] Draft and seal the owner activation receipt with `activation-receipt.mjs`. The
      script fills in the candidate identity and leaves every gate pending.
- [x] Write the 0.0.25 notes covering Sunrise wake-at-unlock, warning visibility
      and clock-jump stability, and bundle-replacement recovery.

## Current-main background recovery integration

The October 23 integration includes main through `35b7587` and restores the closed-window lifecycle and recovery regressions. `BackgroundIntegrationRegressionTests` checks explicit last-window process retention. `BackgroundEnforcementTests` checks real timer-driven lockout with zero ordinary windows. Isolated CI runs the UI test because local macOS killed the unsigned runner before bootstrap. The pull request records current-main verification results. Signed background-service acceptance remains a release gate.

The integration also isolates command-line development uninstall from production and privileged state. A sandboxed regression exercises the actual script. Background acceptance sessions suppress app termination and shutdown even if settings enable shutdown. Ordinary Debug builds require explicit signed-fixture opt-in before supervisor registration.

## Universal embedded executables

- [x] Keep the browser host's `@main` declaration in a named Swift source file
      rather than reserved `main.swift`, so universal SwiftPM builds select library
      parsing without product-specific compiler flags. Preserve entrypoint bytes,
      architecture verification, staging isolation and signing behavior.
- [ ] Verify entrypoint repairs with the focused hosted `browser-bridge` scope
      before tagging a candidate. Keep ordinary full CI's unsigned universal-tool
      packaging distinct from the final signed archive and installed acceptance.

- [x] Build all five embedded tools for the app's resolved Xcode architectures,
      preserve Debug staging and signing behavior, and reject Release artifacts
      missing Apple silicon or Intel slices. See `Documentation/RELEASE.md`.
      Packaging regressions exercise the real Xcode shell phase with synthetic
      Mach-O fixtures; a real universal package build verifies toolchain output.
      Signed candidate, installation, and update acceptance remain release gates.

The integrated graphical run exposed four stale setup and assistant-access tests. Their repair retains schedule-consent and navigation assertions, queries the native checkbox directly, matches long explanatory text through a predicate, and checks the selected Settings page independently of its permission health.

The full marketing sweep also verifies current shortcut-blocking status and remediation copy, native zero-budget values, and the current reflection editor. The healthy Settings matrix uses an explicit ready fixture rather than the capture host's helper state. Denied-access, interrupted-tap, and helper-failure states remain separate asserted captures. The five observed capture failures in CI run 40026791620 provide the regression evidence.

Ordinary visual captures preserve synthetic permission and interrupted-keyboard health across app activation. Background acceptance still refreshes live permission and recovery state. The native activation regression failed before the guard. The capture preflight now exercises the complete distinct-Settings and menu matrices before the full layout sweep, including numeric native stepper values.

## Disposable signed updater acceptance

- [x] Resolve updater controls by their window and stable accessibility
      identifiers so Touch Bar copies cannot make an installation click ambiguous.
- [x] Read the offered version from AppKit accessibility values as well as
      labels and capture the offer before checking it. Reject absent or different
      version text; keep actual installation/relaunch and exact-byte acceptance.
- [x] Separate a reviewed updater UI harness from the candidate's immutable
      producer commands. Validate source authority before checkout and retain both
      provenance commits without changing the signed product or fresh-install mode.
- [x] Extend the existing signed-installer lane with an opt-in real Sparkle
      upgrade from the pinned older signed build to the explicitly selected newer
      candidate. Keep original fresh installation available; preserve exact origin,
      DMG, key, configuration, source verifier, and installed-file checks.
      Localhost transport and the testing feed override stay in the disposable
      hosted user's context, with cleanup on success and failure.
- [ ] Complete and retain the actual signed updater UI/bytes result for the
      release candidate. Source and boundary tests do not establish this outcome.
      Populated owner data, helper/permission continuity, and recovery remain
      separate installed-device acceptance; no public feed or owner settings change
      is required to run the disposable updater check. See `RELEASE.md`.

- [x] Bind fresh-installer artifact verification to the selected candidate's
      validated immutable producer source and its own fresh signed UI walkthrough.
      Both dispatched signed modes require the explicit version, run, source and
      DMG hash; PRs run boundary checks without selecting/installing a candidate.
      Unsupported producers fail clearly; the pinned older build is an upgrade
      baseline only. Newer candidates keep their architecture and trust gates.
- [ ] Retain passing fresh-install and older-to-newer Sparkle UI/bytes receipts
      for the same final candidate. Version-neutral harness tests do not replace
      those signed outcomes.

## Release check dependency isolation

- [x] Run the installed shared Astro formatter comparison in the website unit lane, where its dependencies are installed. Keep native packaging/source checks dependency-free so release CI reaches the native checks. This changes test placement only; product behavior and release acceptance requirements are unchanged.

- [x] Keep the background lifecycle window assertion scoped to its injected router, so concurrent account and snapshot tests cannot contaminate its result. Retain the timer-driven lockout, running-enforcement, no-activation, and no-Settings assertions; stop the test model during cleanup. Production behavior is unchanged.

## CLI launch repair evidence

The first behavior slice repairs the documented `schedule show` and `activity --days` invocations, rejects nonpositive reflection ranges, reads budget counters from persisted runtime authority and applies the app's configured reset policy, preserves JSON arrays for empty exports, and propagates activity/reflection read failures. Legacy overrides fail before queuing and direct the user to in-app confirmation. The root help identifies beta status.

Targeted regressions reproduced parser failures, invalid reflection acceptance, locale-based reset boundaries, and false override acceptance before their fixes. Schedule inspection now identifies inactive rules, hours-based triggers, and pending changes in plain text and JSON. Extension requests with result lookup, protected-work JSON, audit export, and emergency recovery have targeted regression coverage. Final integrated verification and signed acceptance for the updated CLI remain open. No wire shapes or approval policy changed. Local runtime format 2 retains committed extension request receipts until queue acknowledgement; see `Documentation/cli-request-recovery.md` before considering rollback.

The CLI adds approved extension requests, strict request-status lookup, stable request IDs, and retained audit export. Retrying an identical request ID reuses its retained record; conflicting content fails. Queue writes reject corrupt state, overflow, and lock failures instead of overwriting requests or proceeding without the lock. The app retains committed extension receipts across failed acknowledgements and restart. `schedule set` remains available as beta. Curfew commits schedule changes with their recovery receipts. The CLI preserves existing protocol shapes and the app's approval/cooldown policy.

- [x] Standardize GitHub Packages setup through the shared bootstrap engine, preserve explicit CI tokens, and preflight actual package access before pnpm installation. Curfew's launcher forwards setup/check and pins the verified shared release; see `Documentation/github-packages-setup.md` for repeat runs and rollback.

Budget inspection now uses persisted grant counters and preserves consumed uses when the weekly limit or reset weekday changes. It fails when runtime authority is missing, corrupt, oversized, or unsafe. CLI activity/reflection inspection opens SQLite read-only and validates an existing schema instead of creating one. Settings and activity formats remain unchanged; extension request recovery migrates the local runtime record. Runtime files that were symlinked or multiply linked are rejected conservatively by both the CLI and the app's existing restore path.

- [x] Preserve schedule editing in the beta and route its time-based changes through the existing approval policy. Root parser tests cover both schedule inspection entry points and editing. The schedule recovery regression verifies retries preserve newer edits.
- [x] Verify clean Homebrew install and upgrade using the public tap on isolated macOS runners. The tap distributes the current release while the next app release carries the expanded beta commands.
- [x] Give users a preview-first way to free space in a full approval queue. Keep pending requests and unacknowledged grant recovery records.

- [x] Reject candidate tags without matching Sparkle release notes before signing. The 0.0.17 staging run stopped before opening Sparkle because its tagged source lacked the notes.

## Signed warning, lockout and override driver

The opt-in `testSignedWarningLockoutAndOverride` observes the exact installed signed
app on a real disposable hosted account. It reads existing setup consent, refuses
a shutdown-enabled or unbounded schedule, observes the real warning and healthy
lockout, waits the five-minute cooldown, rejects a short hold and checks the
three-second confirmation restores working status. It never seeds preferences,
grants Accessibility, changes time or substitutes a demo fixture.

The receipt validator's 12 synthetic cases passed independently after an observed
missing-export RED. This is validator evidence only. The signed-installer workflow
runs those boundaries and compiles the new driver on PRs without executing it.
Actual execution still requires a separately prepared disposable account through
real setup and existing permission consent. No such fixture was provisioned or
permission granted in this change. Do not dispatch a pretend fresh-host lockout
run or count compilation as `signedDevice` acceptance. Clock correction, sleep,
login, populated-data recovery and active-service rollback remain separate gates.

## Liquid Glass materials and live UI snapshot harness

- [x] Adopt macOS 26 Liquid Glass materials across surfaces (`CurfewTheme.liquidGlassCard`, `liquidGlassCapsule`, `sidebarGlass()`, and bevel highlights in `SundownCapsuleButtonStyle` and `CurfewPrimaryButtonStyle`).
- [x] Support high-contrast solid backgrounds when Reduce Transparency is active.
- [x] Keep the main workspace sidebar on the opaque `canvasStrong` surface: `sidebarGlass()` let the desktop show through behind the selected row and failed the native workspace contrast audit.
- [x] Upgrade morning and evening reflection cards, floating countdown timers, streak capsules, and toolbar mode bars with translucent glass styling and SF Symbol animations.
- [x] Upgrade headless snapshot engine (`DestinationSnapshotTests`) to render live in-process `NSWindow` + `NSHostingView` frames, eliminating headless AppKit control fallbacks (🚫).
- [x] Standardize screenshot outputs to `build/screenshots/` and add `just snapshot` recipe.

## Horizon lock, warnings, transitions and screen saver handoff

- [x] One voice pack (`VoicePack.standard`) holds every line in the launch design's default voice; the lock says "That's the day." instead of rotating status reports.

## Theme and voice

A theme is a sky palette, a clock style and a voice. Settings > Rest screen is the editor: the real rest screen on top (the lock, the screen saver's clock, Today in the last half hour with the warning notice, and Sunrise, drawn full size and scaled), then Sky, Clock and Voice as plain rows. Every change shows in the preview at once and is saved locally as it is made.

- [x] Three authored palettes (Sundown, Desert, Polar), each a complete set of Horizon ramps, grounds and moon faces. Saved `sundown`, `warmAmber` and `coolTwilight` choices map onto them, so older preferences keep their warm or cool mood; the soft-light tints are gone.
- [x] The shader reads every palette colour, the moon included, from `HorizonPalette.shaderTable`; the CPU renderer reads the same palette. The theme reaches every sky through `\.horizonPalette` at each window's root and through the rest scene's appearance, so Today, the menu bar, the lock, Sunrise, setup's lock preview and the screen saver draw the same sky. The widget draws no sky.
- [x] Three complete voice packs (Firm, the default; Gentle; Playful). `TodayVoice` is folded into `VoicePack`, and Today, the menu bar, warnings, notifications, the lock, the override composer, the close-out and Sunrise all read the model's active voice.
- [x] "Your own words": the lock's headline, the four warning lines, the Sunrise greeting and question, and the override question, each in one row with its moment, the voice's line as placeholder and a way back. Lines are trimmed, kept on one line and capped at 60 characters; empty means the voice's line. The former free-text personal message is the lock's own words, migrated on load, and still reaches the screen saver only with consent.
- [x] The lock's clock uses the chosen clock style; the clock position applies to the screen saver.
- [x] Reduce Transparency panels (the lock's panels, glass buttons and the warning notice) take the active palette's night. Today's legibility shade is this moment's own far sky, darkened, so it reads as deeper sky in every palette.
- [ ] Judge the palettes on screen through the Metal shader on a real display (headless renders use the CPU reference), and the saver's palette and words in the system screen saver host.
- [x] Warnings: one night-tinted glass notice with the stage line and a seconds countdown at every stage, built once per display; notifications titled "N minutes to curfew" with the stage line as body; "1 more minute"; "Still with it?" presence nudge.
- [x] Arriving: a two second move that starts when a lock window is first seen, shared by every display; Reduce Motion gives a 0.3 s fade.
- [x] Locked: the prototype's lock layout, "This Mac" copy, one-sentence VoiceOver announcement with focus on the clock, anchored curfew so a lock that starts before its scheduled curfew keeps its night.
- [x] Sunrise lead-in on the lock: "Nearly morning." / "Unlocks in N minutes".
- [x] Override composer with progress, cooling off and `HoldToConfirmButton`.
- [x] Evening close-out copy and the one thing yes or no, stored with `recordOneThingOutcome(done:)`.
- [x] Leaving: windows fade to the desktop after release (0.3 s under Reduce Motion), passing input through.
- [x] Screen saver handoff: Curfew's proven saver by default; the selected saver only by an opt-in offered when one is selected; nothing over a running saver; no dead "Rest now".
- [ ] Verify on a spare Mac with a real lock: arrival under a running saver and after display sleep, leaving fade, kiosk focus, VoiceOver announcement, glass legibility of the notice over light wallpapers, the saver's first full-screen receipt, and the selected-saver option.
- [x] Keep unit-test hosts invisible: a process hosting unit tests takes the accessory activation policy, inserts no menu bar item and opens no main or setup window, so several `xcodebuild test` runs across worktrees no longer appear as several running copies of Curfew. Presentation only; enforcement arming is unchanged and still requires a loaded test runtime. The host is briefly a foreground app (under a second) before the policy applies.
- [x] Keep typing in the evening close-out and the override composer once the lock has arrived: the lock's words and controls sit beside the sky instead of inside its per-frame timeline, with their own timeline running only while the arrival plays, so the sky's frames no longer redraw the form under the cursor, and the night panel's glass sits behind the form rather than around it, so a click gives the answer field keyboard focus. The lock's clock takes VoiceOver focus only when nothing on the lock waits for words, so the close-out and the override composer keep focus. The close-out's first written question takes focus when it appears, as the override composer and Sunrise already do. Rollback moves the lock layer back into the sky's timeline in `RestScreenView` and restores the glass in `NightPanelSurface`.
- [x] The lock clock and Today's headline read as text to VoiceOver and the accessibility audit, and the Sunrise headline is spoken without a lone full stop. The words on screen are unchanged.
- [x] The warning notice counts down from the demo fixture's fixed clock, so captures and UI tests read the same minutes at any hour; real sessions still count from the wall clock. The continuity demo allows the screen saver handoff, so it shows "Start the screen saver" after the close-out.
- [x] UI tests follow the Horizon screens and the Settings copy: the 340-point popover and its rows, "More time and overrides", the one Curfew helper row, the override's character progress, the rest screen's theme editor and Today's off state.
- [x] The Curfew helper row asks for approval whenever the helper or its login item is waiting for it, including in builds without a restart agent, instead of falling through to "isn't set up". Release builds, which have the agent, behave as before.
- [x] Demo sessions show the lock already settled, because the fixture's clock may stand still; the lock's words and the override entry appear at any hour of the day. UI tests launch Curfew without restoring the previous test's windows.

- [x] Build all four embedded tools for the app's resolved Xcode architectures,
      preserve Debug staging and signing behavior, and reject Release artifacts
      missing Apple silicon or Intel slices. See `Documentation/RELEASE.md`.
      Packaging regressions exercise the real Xcode shell phase with synthetic
      Mach-O fixtures; a real universal package build verifies toolchain output.
      Signed candidate, installation, and update acceptance remain release gates.

## WindowServer sleep crash and performance audit

- [x] Reconcile warning, lockout, floating timer, and daybreak overlay windows
      in place via mutable observable content models and `displayID`-keyed window
      dictionaries (`OverlayWindowReconciler.swift`), pruning
      disconnected displays safely with `isReleasedWhenClosed = false`. Stops 1 Hz
      `NSHostingView` replacement that leaked `NSCampoLightweightUIHostWindow`
      instances and triggered >40 s synchronous WindowServer teardown hangs on sleep/wake.
- [x] Pause `SundownSky` `TimelineView` animation while displays sleep using
      `DisplayActivityState` (`screensDidSleepNotification` / `willSleepNotification`
      and wake counterparts), move the static radial vignette outside `TimelineView`,
      and guard invisible sun/star sublayers.
- [x] Eliminate redundant 1 Hz main-thread I/O and process/security scans: gate
      `ShutdownWorkflow.needsProtectedWorkContext(at:)`, skip unchanged disk writes
      in `CurfewObservedStatusPublisher`, throttle `touchLegacyAppHeartbeat()` to
      30 s, reuse `LockoutDeadlineStore.load()` in `reconcileDurableLockoutDeadline()`,
      avoid double `pollAndUpdateEnforcementHealth()` per tick, guard unlocked
      ownership checks, skip SQLite `workedMinutesToday` in `.time` mode and cache
      by `(recorder, startOfDay, mutationCount)`, short-circuit disabled sources in
      `LiveProtectedWork`, lazy-evaluate `AuditLog.emitIfChanged` detail closures,
      add `PRAGMA busy_timeout = 2000` in SQLite stores, and replace `O(n log n)`
      resorts when timestamps are already ordered in `WorkTimeAggregator`.
- [x] Reduce SwiftUI 1 Hz invalidation and formatter churn: expose day-granular
      `currentDayToken` / `currentDayDate` for `JournalView` and `ThisWeekView`,
      memoize `reflections(inWeekOf:)`, reuse `statusLine` in `menuBarHeaderLine`,
      load `ShareLink` Markdown lazily via `Transferable`, use deterministic IDs on
      `DayIntervention`, replace `Timer.publish` with `.task` in `SettingsView` and
      `GettingStartedView`, use `Date.FormatStyle` / `ISO8601FormatStyle`, and
      cache `IOPlatformUUID` in `DeviceRegistry`.
- [x] Close resource leaks and background write churn: call `CFMachPortInvalidate`
      in `LockoutKeyInterceptor`, add `ownsSession` + `deinit` `invalidateAndCancel()`
      across `URLSession` owners, add `deinit` cleanup and frame-rate capping in
      `CameraPresenceEngine`, guard unchanged `@Observable` writes and set timer
      tolerances in `CalendarMonitor` and `DeviceRegistry`, skip CloudKit heartbeat
      writes while idle, deduplicate `TaskBrowserEnforcementController.refresh(at:)`,
      skip redundant daemon/MCP disk rewrites, and tail-seek `AuditLogWriter.lastLine(of:)`.
- [ ] Run `CurfewUITests` and observe a multi-hour sleep/wake hardware cycle on
      macOS to verify end-to-end UI layout and overnight wake behavior in the
      installed app. See `Documentation/performance-audit.md`.

## Full-screen lockout coverage and immersive warnings

Design: [full-screen lockout and warnings](fullscreen-lockout-and-warnings.md), [coverage flow](fullscreen-coverage-flow.mmd). Execution: [implementation plan](internal/fullscreen-lockout-and-warnings-plan.md).

- [x] Move warning, lockout, and daybreak overlays onto a shared `OverlayPanel` (`NSPanel` with `[.borderless, .nonactivatingPanel]`, `.ignoresCycle`, and unconstrained full-display `constrainFrameRect`), raising lockout and daybreak panels to `CGWindowLevelForKey(.screenSaverWindow) + 1` (1001) while keeping assistive and security shielding windows above them.
- [x] Add local-only `FullScreenLockoutMode` (`coverAndRecover` default, `coverOnly`, `exitFullScreen`) to `CurfewSettings` with backward-compatible decoding.
- [x] Implement the pure `LockoutCoverageEvaluator` state machine: cheap checks on every tick, window-list reads only on a change, a failed check, or an audit every 2 s in use and 10 s idle, a system and assistive allowlist, a 35% area threshold, and timed recovery steps.
- [x] Wire `LockoutCoverageMonitor` to the live window list, Space and app notifications, panel reattachment, leaving full screen or hiding the app, and display sleep. Record `lockout.coverage_changed` in the audit log.
- [x] Show the lock again when a display sleep is cancelled.
- [x] Test the lock against a real full-screen app on the isolated CI Mac (`FullScreenLockoutTests`).
- [x] Preserve `Ctrl+Option+Arrow` VoiceOver navigation in `LockoutShortcutPolicy` while blocking `Ctrl+Cmd+F` and `Fn+F` native full-screen toggles.
- [x] Show warnings while Curfew is the front app, and mark the last five minutes time-sensitive.
- [x] Add `IsSecureEventInputEnabled()` health polling (`EnforcementHealth.degradedSecureInput`, rising-edge `lockout.secure_input_detected` audit events), expose `FullScreenLockoutMode` in Settings → Limits, and hide ordinary Curfew windows during lockout in `LockoutFocusController`.
- [ ] Add the time-sensitive notification entitlement to the production profile. Without it macOS delivers those warnings as ordinary ones, and Focus can hold them.
- [x] Add immersive Horizon dusk warning visuals, full-screen Space notice re-attachment with inline extension, optional fallback chimes, and trackpad Space-swipe gesture blocking.
- [x] Merge the two pre-curfew warning designs into one (December 8, 2026). The interactive notice ("15 more minutes", "Call it a day", click to open, 20 s auto-dismiss unless attended, expiry at zero, "30 min left" with seconds only in the final minute) replaces the earlier notice's inline extension button. One `ImmersiveWarningOverlayView` now draws the continuous dusk dim (`WarningDusk.progress`, elliptical vignette, flat dim with a warm-white outline under Reduce Transparency) under the T-30/T-15 entry shimmer and the final-minute border pulse; the stage-stepped `WarningStage` vignette opacities, `WarningDimView` and `WarningTintState` are gone. The notice, the overlay and the lock keep one window per Space (`SpaceWindows`) instead of joining every Space and re-ordering on a Space change, and the notice keeps `.ignoresCycle`. The notice's frame is measured from the whole screen below the menu bar or notch with the window's fitting height, so it no longer jumps in full-screen Spaces. A window made for a newly visited Space does not replay the shimmer. The chime, Secure Keyboard Entry detection and the Dock gesture stream blocking (raw types 29, 30 and 31) are unchanged. Rollback is a revert; no stored data changes.
- [ ] Verify the signed build on real hardware across native full-screen, Split View, multi-monitor separate Spaces, Secure Keyboard Entry, Focus/DND warnings, VoiceOver navigation, and work/a11y HUD coexistence.

Rollback: revert the full-screen coverage commit; persisted settings decode with `decodeIfPresent` defaulting to `.coverAndRecover`.

## Curfew and Sunrise reliability

- [x] Open Sunrise when an override that ran past the morning unlock ends, instead of skipping it.
- [x] Register the next morning's wake as soon as this one passes, so a Mac that sleeps early keeps a wake.
- [x] Follow a time zone change in the enforcement engine, so the lock and the Sunrise wake use the same zone.
- [x] Wake the Mac at unlock by default, so waking, unlocking and Sunrise happen together.
- [x] Open Sunrise at the usual morning time after a day off, and wake the Mac for it.
- [x] Keep Sunrise when Curfew relaunches during a remotely extended lock.
- [x] Show Sunrise before an evening close-out that was left unfinished.
- [x] Report a failed wake on Today, in the words of the Sunrise settings pane.

## Architecture and dependency injection refactoring

- [x] Move the file-scoped mutable globals in `CurfewAppModel+*.swift` and the
      weekly and one thing caches onto instance-owned `CurfewAppModelRuntimeState`, keeping
      separate `CurfewAppModel` instances isolated in memory across tests and
      multiple scenes. See `Documentation/architecture-di-audit.md`.
- [x] Unify observable UI/controller state on `@Observable` across
      `AccountSyncEngine`, `AccountEnrollmentController`,
      `TaskBrowserEnforcementController`, and `BackgroundServiceManager`, replace
      the Combine `NotificationCenter` bridge and `cancellables` set in `CurfewAppModel` with a token observer
      cleaned in `deinit`, share one `AccountEnrollmentController` between
      Settings and first-run setup through `AccountEnrollmentOwner` in `CurfewApp`,
      inject `ShutdownControlling` through
      `CurfewAppModel.init(shutdownController:)`, and have `CurfewApp` own the
      `DisplayActivityState` behind `EnvironmentValues.areDisplaysAsleep`.
- [x] Replace 22 `Type+Part.swift` extension files with standalone types
      (`OverlayWindowReconciler`, `NativeAccountSyncWireMapper`,
      `AccountDeviceIdentityStore`, `AccountReadyReauthorization`,
      `PrivilegedHelperRepairRunner`) and standalone SwiftUI settings panel views
      under `Curfew/UI/Settings/`.
- [ ] Replace the seven `+` files that remain outside `CurfewAppModel`: one
      each for `LockoutCoverageMonitor`, `OverlayCoordinator`, `RestSaverLauncher`
      and `RestScreenSettingsView`, and three for `GettingStartedView`.
- [ ] Replace the remaining `RuntimeEnvironment.isUnitTestHost` branches with
      explicit live vs. no-op collaborators passed from `AppContainer`, pass
      window presentation through a `WindowPresenting` protocol instead of
      `SettingsWindowReader`, and introduce `Clock`, `StoragePaths`, and
      instance-based `CurfewKit` repositories (`MCPRequestQueue`,
      `ClaudeDesktopRegistration`, `UninstallCoordinator`, `EnforcementOwnership`).
- [ ] Decompose `CurfewAppModel` into flat `@Observable` stores
      (`ScheduleStore`, `ActivityHistoryStore`, `ReflectionJournalStore`,
      `WidgetSnapshotWriter`, `MCPConsentStore`, `EnforcementStore`) plus
      `EnforcementEffects` behind `AppContainer`, switch single-screen views to
      required initializer parameters, and wire CLI/daemon binaries through per-process
      `ToolContext` structs.
# SSH enrollment and account settings

- [-] Add an SSH enrollment path that keeps OAuth and device keys on the Mac
  being enrolled, accepts the existing Recovery Key without echo, and resumes
  safely after interruption. Verify the signed app and live app adoption.
- [-] Exchange authenticated encrypted schedule records between enrolled Macs.
  Pull before publishing, preserve device-local settings, and apply remote
  schedule changes through the local cooldown policy. Verify a real two-Mac
  exchange rather than treating an account status poll as synchronization.
  The pull side is done: each poll reads `account_settings` records, verifies
  the enrolled writer's signature, decrypts, and validates a strict schedule
  body (all seven days, fixed-time mode, no unknown keys). Any failure marks
  the settings channel unhealthy and applies nothing. A Keychain ledger keeps
  the newest accepted version per record across relaunches and rejects an
  older version or a different record reusing an accepted version. The newest
  accepted schedule goes through `queueScheduleUpdate`, so a looser schedule
  waits out the 24-hour cooldown and never applies during a lockout.
  The app consumes `AccountScheduleV1` from curfew-protocols 0.0.16 through
  its generated Codable type, plus the schema rules Codable cannot express
  (`schemaVersion` 1, no unknown keys, `HH:MM` times, a 1–1440 hours limit, an
  empty exception). Time, hours, and combined days all map onto `DayRule`,
  including a retained hours limit and the reserved exception. The coordinator
  stays on 0.0.13 and stores the record opaquely, so the bump adds no new
  plaintext shape on the wire. Publishing local edits is still to do.
  Rollback: revert the reader and the 0.0.16 pin; the ledger key is ignored by
  older builds.
- [ ] Define and implement account-wide budget accounting. Per-device counters
      and eventual synchronization alone cannot prevent two offline Macs from
      spending the same remaining grant. The account needs an explicit reservation
      or offline allocation policy before it can enforce a shared budget.
