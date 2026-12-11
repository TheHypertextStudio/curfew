# Todo Test Matrix

## Helper handoff after an app replacement

- `BundleHandoffPolicyTests` covers the unchanged, settling, still-copying, deleted, refused and lockout-deferred cases.
- `BundleHandoffMonitorTests` renames a staged bundle over an installed one on the real file system and reads versions from disk.
- `ReplacementBundleVerifierTests` validates real Apple-signed code, refuses a foreign identity and a tampered copy, and pins the production requirements to the signing team.
- `DaemonHandoffServiceTests` drives the real `AuthenticatedDaemonService`: handoff before new discovery, the lockout flag, and deferral while a shutdown is pending.
- `UpgradeRegistrationPolicyTests` covers supervisor fault classification, uninterrupted fault timing across sleep and clock changes, the repair rule and decoding of older health records.
- `ReplacedAppPolicyTests` covers when an app whose bundle was replaced quits: after the supervisor has run from the new version for 60 seconds, never without a healthy supervisor or a complete bundle, and not while something would be interrupted.
- `UpgradeRegistrationRecoveryTests` drives the real managers with injected services: one-time repair, lockout deferral including a lockout that begins mid-repair, wake from sleep, interrupted and failed registration, a lost daemon staying visible, and the removal refusal.
- Not covered: launchd restarting the signed helpers, Background Task Management approval, and a real Sparkle or Homebrew upgrade.

## Local supervisor and daemon clock recovery

- `BackgroundServiceHealthTests` covers the remaining, expired and repeated-correction startup grace in `BackgroundServiceManager`.
- `DaemonHeartbeatClockTests` covers backward corrections, future stamps, missing heartbeats and a fresh-heartbeat control for `DaemonHeartbeatClock`.
- `DaemonHeartbeatReceiptTests` drives the real `AuthenticatedDaemonService`, control and persistence with an injected clock and temporary files. It checks that repeated-stamp receipts start a fresh grace and that failed authentication or persistence keeps the old age.
- `LegacyHeartbeatClockTests` covers atomic replacement at the same timestamp, an unchanged file across a rollback and a missing file.
- `HeartbeatDeliveryPolicyTests` covers the app's delivery cadence: first send, backward correction, the thirty-second boundary and same-instant flood prevention.
- `PrivilegedDaemonWiringTests` drives the full model through rollbacks below the last send and above it inside the send interval.
- `DaemonServiceIntegrationTests`, `SunriseDaemonServiceTests` and `SunriseScheduleIndependenceTests` keep their assertions and pass the heartbeat age through the new policy argument.

## Focused screenshot capture

`scripts/extract-screenshots.test.mjs` runs the extractor against stub `swift` and `xcodebuild` binaries. It checks that no selector runs the whole `MarketingCaptureTests` class, that every declared capture test reaches Xcode alone through either the argument or `CURFEW_CAPTURE_TEST`, that the argument wins over the environment, that typos and other UI tests fail before the build, and that the allowlist equals the capture tests `MarketingCaptureTests` declares across its extensions in every `CurfewUITests` file. The argument cases failed before the extractor read its argument.

## Home page structured data

`landing/tests/unit/structured-data.test.mjs` parses the JSON-LD built from the real `home.html`. It checks the `SoftwareApplication` origin, download URL, MIT license and free-only offer; requires the `FAQPage` questions to equal the page's visible `<summary>` text with tag-free answers; proves answer text cannot close the script element; and checks that only the home layout publishes the graph. It failed before `structured-data.mjs` existed.

## Release copyright notice

`scripts/release-entitlements.test.mjs` requires every `NSHumanReadableCopyright` build setting to read "© 2026 Hypertext Studio. MIT licensed.", matching `LICENSE`. It failed on the Release configuration's "All rights reserved" before the fix.

## Today and the menu bar

Today and the menu bar popover read one resolved `TodayPresentation`; every string comes from the model's active `VoicePack`. Call it a day begins the lock by writing the same `LockoutDeadlineRecord` a scheduled lock writes and arming the helper with it. `MenuBarPresentationModelTests` was observed failing on the old status strings and the past curfew shown during an override before the change.

| Behavior                                                                                                                                                       | Contract coverage                                                                   | Additional acceptance                                                                                            |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- |
| Status lines: "Curfew at", "Curfew in N minutes", "Locked until", locale times; no past curfew during an override; queued later curfew copy; "15 more minutes" | `MenuBarPresentationModelTests`, `EnforcementSnapshotTests/warningSnapshot`         | None                                                                                                             |
| Menu bar glyph sinks toward curfew, rests on the line in the last half hour, loses its sun when locked; spoken time left                                       | `MenuBarPresentationModelTests/glyphFollowsCurfew`, `HorizonMenuBarGlyphTests`      | Status item in a real menu bar                                                                                   |
| Today content per state: countdown and curfew line, warning stage lines, extension offered or exhausted, locked, off, day off                                  | `TodayBehaviorTests` (presentation tests), `LiteralCopyTests/offTodayCopy`          | `just snapshot` Today captures                                                                                   |
| Call it a day only while Curfew is on, the day is running and no override holds the lock open                                                                  | `TodayBehaviorTests/callItADayGate`, `callItADayWhileOff`                           | Keyboard and VoiceOver hold on a signed build                                                                    |
| Call it a day records the stop, writes the durable deadline until the scheduled unlock, locks, raises the evening close-out and stays locked on later ticks    | `TodayBehaviorTests/callItADayLocksDurably`                                         | Lock arrival, helper arming and a relaunch mid-lock on a signed build                                            |
| One thing saves through the morning log, ticks and unticks                                                                                                     | `TodayBehaviorTests/oneThing`                                                       | None                                                                                                             |
| Text over the sky keeps 3:1 (numerals) and 4.5:1 (line, button labels) all day; soft shade only where needed, rendered coverage measured                       | `TodaySkyLegibilityTests`                                                           | Native contrast audit `testWorkspaceHasReadableAccessibleControlsWithoutRestCoveringIt`; real glass over the sky |
| Visual review of Today and the popover                                                                                                                         | `DestinationSnapshotTests/testRenderTodayStates`, `testRenderTodayWindowAndPopover` | Captures use the Reduce Transparency look because system glass does not draw headless                            |

## Theme and voice

The theme editor in Settings > Rest screen changes the sky palette, the clock style and the voice in place. Palettes and voices are pure values in the package; the app reads one active palette and one active voice from the model.

| Behavior                                                                                                                            | Contract coverage                                                                                                                                       | Acceptance still required                                    |
| ----------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| Palettes are complete, distinct, darken toward night, brighten toward the light, keep warm white legible on the lock and the ground | `HorizonPaletteTests`                                                                                                                                   | On-screen judgement through the Metal shader                 |
| Shader and CPU renderer draw the same picture for every palette: one table, moon included, nothing baked into the shader            | `HorizonPaletteTests/shaderTableMatchesPalette`, `shaderReadsWholeTable`, `rendererUsesPalette`, `HorizonShaderLibraryTests`                            | GPU pixel comparison on a real display                       |
| Today's text stays legible in every palette all day                                                                                 | `TodaySkyLegibilityTests/todayTextIsLegible(palette:)`                                                                                                  | None                                                         |
| Voices obey the word rules (sentence case, no exclamation marks or dashes, banned words), are short and distinct                    | `VoicePackTests/rules`, `sentenceCaseAndShort`, `voicesAreDistinct`                                                                                     | Reading review                                               |
| Own words validated and laid over the voice; empty means the voice's line                                                           | `VoicePackTests/customLines`, `settingLines`, `RestAppearanceThemeTests/customLineNormalization`                                                        | None                                                         |
| Older records load: palette names, the free-text message carried into the lock's words, unknown voice falls back                    | `RestAppearanceThemeTests/legacyRecordMigrates`, `voiceDecoding`, `RestAppearancePreferencesTests`                                                      | Upgrade on a real Mac with saved preferences                 |
| Every surface speaks the active voice and draws the active palette; changes persist                                                 | `ThemeAndVoiceTests`                                                                                                                                    | Notification banners on a signed build                       |
| Screen saver receives the palette and the consented words through the validated export                                              | `RestCompanionExportTests`, `RestCompanionSceneBridgeTests`, `RestScreenSaverSessionTests`                                                              | `RestScreenSaverHostAcceptanceTests` in an allocated session |
| Visual review of the editor, each voice on the lock, each palette at day, last hour, dusk and night, Today, the lock and Sunrise    | `DestinationSnapshotTests/testRenderThemeEditor`, `testRenderThemeLockVoices`, `testRenderThemeSkies`, `testRenderThemeToday`, `testRenderThemeSunrise` | Liquid Glass and shader on screen                            |

## Journal day records

The Journal reads what the person did, not whether the lock fired. Two local facts are recorded as activity events: `day_ended` (signed minutes from that day's scheduled curfew; note `called_it_a_day` or `lock`) and `one_thing_answered` (note `done` or `not_done`). Neither changes a reflection, MCP schema or sync shape. Package contracts were observed failing on missing types before the Journal domain was added.

| Behavior                                                                                                                             | Contract coverage                                                                                          | Additional acceptance                                       |
| ------------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------- |
| Day end storage and recovery of the scheduled curfew                                                                                 | `DayEndingStorageTests`                                                                                    | None                                                        |
| Lock records "the lock ended it" once per day, across a relaunch; Call it a day wins when earlier                                    | `JournalDayWiringTests/lockRecordsOnce`, `lockAfterExtension`, `calledItADay`, `calledItADayOutsideWindow` | Call it a day action and its lock: see Today below          |
| One thing answer stored against the day, including after midnight                                                                    | `DayEndingStorageTests/oneThingEvents`, `JournalDayWiringTests/oneThingOutcome`                            | Evening close-out UI                                        |
| Per-day record: extension plus override, midnight crossing, schedule change, day off, DST, time zone, override log fallback, no data | `JournalDayBuilderTests`                                                                                   | None                                                        |
| Period summary, median and week/month/year periods                                                                                   | `JournalSummaryTests`, `JournalPeriodTests`                                                                | None                                                        |
| Weekday, readiness and day ending patterns with thresholds and reasons                                                               | `WeekdayPatternTests`, `ReadinessPatternTests`, `DayEndingsPatternTests`                                   | Pattern wording belongs to the Journal pull request         |
| Trend lines and year totals                                                                                                          | `JournalTrendTests`, `JournalYearInReviewTests`                                                            | Rendered year time card                                     |
| Retention of at least 400 days                                                                                                       | `JournalRetentionTests`, `JournalDayWiringTests/retention`, `LifecycleWiringTests/dayRolloverTrims`        | Published privacy and retention policies still say 52 weeks |
| Deterministic Debug-only sample data                                                                                                 | `JournalSampleDataTests`                                                                                   | Journal snapshots                                           |

## Journal screen

The Journal shows what the person did, laid out as the approved prototype (`journal-prototype.html` in the launch design). Its words, numbers and chart geometry come from `JournalScreen`, built from the day records with no view involved; the presentation tests were observed failing on the missing types before the screen was written. Views are SwiftUI shapes laid out per day so each column and its two row marks form one hover, focus and VoiceOver target.

| Behavior                                                                                                     | Contract coverage                                                                              | Additional acceptance                                                           |
| ------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| Period labels, previous period names, durations, clock times and curfew-relative phrases                     | `JournalPresentationTests/periodLabels`, `previousNames`, `durations`, `offsets`, `tickLabels` | None                                                                            |
| Headline sentence and the four tiles with comparisons; none in year range                                    | `JournalPresentationTests/headline`, `comparisons`, `tiles`, `tilesYear`                       | Rendered tiles in `just snapshot`                                               |
| Chart scale, ticks, week columns, days with nothing or no stop time recorded, extreme labels, year grid bins | `JournalPresentationTests/chartScale`, `columns`, `extremes`, `heatBins`                       | Rendered chart and grid, light and dark                                         |
| First days, a period without working days, days before stop times                                            | `JournalPresentationTests/noHistory`, `noWorkingDays`, `noStops`                               | `curfew-journal-empty-*`, `curfew-journal-before-stop-times-light`              |
| Navigation stops at today and the first recorded period                                                      | `JournalPresentationTests/navigation`                                                          | None                                                                            |
| Pattern sentences with the days they rest on or the reason there is nothing yet                              | `JournalPresentationTests/patterns`, `earnedPatterns`                                          | None                                                                            |
| Overrides in the person's words and the more time total                                                      | `JournalPresentationTests/words`, `emptyWords`                                                 | Long reasons wrap in `curfew-journal-single-day-light`                          |
| Table rows as full sentences, opened details, latest twelve in year range                                    | `JournalPresentationTests/tableRows`, `yearTable`                                              | `curfew-journal-week-expanded-light`                                            |
| Sample history only in the Debug demo model                                                                  | `JournalDemoWiringTests`                                                                       | None                                                                            |
| Hover and keyboard detail, VoiceOver reading of each day                                                     | None                                                                                           | Manual: arrow keys through the chart and grid, VoiceOver on the chart and table |

## Journal time card

The year range's time card is worked out from the day records by `JournalYearReview`, `JournalTimeCardCalendar` and `JournalTimeCardSkyline` with no view involved, and the choices by `JournalTimeCardChoices`; these tests were observed failing on the missing types before the card was written. `DestinationSnapshotTests/testRenderJournalTimeCard` renders every stock, pattern, sky and headline as the exported image, and the stage at rest, lifted and customizing in light and dark.

| Behavior                                                                                                      | Contract coverage                 | Additional acceptance                                        |
| ------------------------------------------------------------------------------------------------------------- | --------------------------------- | ------------------------------------------------------------ |
| Threshold, the three headlines, footer counts, spoken summary, no written words, export size and name         | `JournalYearReviewTests`          | `curfew-time-card-*` exports                                 |
| Calendar punches: a slot per working day, week order, weekend and seven-day workers, July band, month labels  | `JournalTimeCardTests` (calendar) | `curfew-time-card-*-calendar`                                |
| Skyline punches: self-ended evenings only, curfew gutter, 5, 10 or 15 minute bins, peaky years, clamped tails | `JournalTimeCardTests` (skyline)  | `curfew-time-card-*-skyline`                                 |
| Choices: defaults follow appearance and theme sky, explicit choices hold, persistence, shuffle, sky swatches  | `JournalTimeCardTests` (choices)  | `curfew-journal-time-card-*` at rest, lifted and customizing |
| Editing, drag, Share, Copy and Save, hover lift, Reduce Motion, VoiceOver and keyboard                        | None                              | Manual in the running app; snapshots draw no Liquid Glass    |

## Sunrise gate

The gate, its steps, the wake rules and the Shortcut runner are covered without native power, XPC or a real Shortcut: every effect is injected.

| Behavior                                                                                                | Contract coverage                                                                                                              | Additional evidence                 |
| ------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------- |
| Steps: defaults, migration from morning prompts, reconciliation, note never required, storage           | `SunriseStepsTests`                                                                                                            | None                                |
| Gate pages: note joins the next question, blank questions left out, required and skippable advancing    | `SunriseGatePagesTests`                                                                                                        | `just snapshot` gate renders        |
| Last night's note and today's one thing from saved reflections                                          | `SunriseDayTests`, `SunriseIntentTests`                                                                                        | None                                |
| Cold start and relaunch open the gate; an answered morning does not                                     | `SunriseGateTests/coldStartOpensGate`, `coldStartAfterAnswerStaysClosed`                                                       | Real relaunch on hardware           |
| Answering saves the one thing for Today and the Journal and releases the Mac; empty pages still release | `SunriseGateTests/answeringSavesAndReleases`, `emptyPagesRelease`, `requiredStepHolds`                                         | None                                |
| No wake while Curfew is off or before a day off; release at unlock without a gate                       | `SunriseGateTests/curfewOffPlansNoWake`, `unlockWithoutGateReleasesHold`, `SunrisePresentationPlanTests/skipsUnlockIntoDayOff` | Self-wake on hardware               |
| Sunrise and its wake after a day off                                                                    | `SunriseGateTests/dayOffOpensGateInTheMorning`, `SunrisePresentationPlanTests/morningAfterDayOff`, `skipsUnlockIntoDayOff`     | Self-wake on hardware               |
| Sunrise after a remote hold, and before an unfinished evening close-out                                 | `SunriseGateTests/remoteHoldAfterRelaunchKeepsGate`, `sunriseBeforeUnfinishedEvening`                                          | Remote hold across a real relaunch  |
| Blocked wake said on Today                                                                              | `SunriseGateTests/blockedWakeIsSaid`, `batteryIsSaidInTheEvening`, `unwantedWakeIsNotSaid`                                     | Open the link on an installed build |
| Shortcut listing and running behind an injected launcher; quiet failure notice                          | `SunriseShortcutRunnerTests`, `SunriseGateTests/shortcutRunsAfterRelease`, `shortcutFailureIsQuiet`                            | A real Shortcut from the signed app |
| Wake status sentence and auto-shutdown warning                                                          | `SunriseWakeStatusCopyTests`                                                                                                   | `just snapshot` settings renders    |
| Sunrise settings pane reachable and starting with wake off                                              | `SettingsSectionTests`, `CurfewUITests/testSunriseSettingsStartWithWakeOff`                                                    | UI tests run in CI only             |

## Rest customization, native screensaver and Sunrise

See [the approved feature design](rest-experience-features.md). Preference contracts establish behavioral failing-first coverage before normalization/persistence implementation; the preference, scene and pure wake-planning package contracts pass; rendered and native integration remain required. Missing symbols and setup/compile errors are not behavioral RED. Final acceptance requires actual native and physical verification. The strict lint gate includes changed shared-core policies and package contract tests; behavior-preserving helper extraction retains the same contract suites and public phase spellings.

| Behavior                                  | Contract coverage                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | Additional acceptance                                                                                                                  |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| Local appearance defaults and persistence | `RestAppearancePreferencesTests`: migration, partial/corrupt decoding, Unicode message cap, color/focal limits, owned-image names, independent opt-ins, store recreation                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Actual app settings migration and local-only account behavior                                                                          |
| No synced appearance or private content   | `RestAppearanceSyncIsolationTests/storeIsolationAndRecreation` compares untouched persisted settings bytes and semantic settings equality alongside the separate local store, without depending on Codable dictionary enumeration order                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | Companion export must exclude journal/drafts/account/recovery data                                                                     |
| Scheduled Sunrise plan                    | `SunriseWakePlannerTests` covers timing, bounds, explicit power policy, replacement/dedup, finite inputs and scoped cancellation against the pure planner with passing package contracts                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Authenticated helper, durable recovery and actual IOKit scheduling remain separate                                                     |
| Scheduled anchor in actual rest view      | `RestAppearanceSceneTests` observed non-nil remote-derived dates and Sunrise instead of neutral all-day before removing that actual-view fallback; retained scheduled morning under stronger restrictions already passes. Native GREEN for the correction remains required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Scheduled timestamps remain separate from enforcement                                                                                  |
| Shared scene and customization            | `RestSceneSnapshotTests` covers neutral expiry/malformed inputs, lead boundaries, midnight, clock changes and Codable parity against the pure resolver; package contracts pass and shared rendered integration remains required. `RestAmbientSceneTests/missingOccurrenceUsesNeutralNight` has observed the actual renderer’s incorrect daylight fallback before restoring neutral night. `RestBackgroundImageStoreTests` in the shared visual package has observed failures for valid JPEG/PNG/HEIC copies, original independence, size/dimension bounds and owned removal before implementation; valid bounded imports and idempotent owned removal pass. Corruption and foreign removal remain negative contracts. `testRestScreenSettingsStartWithSafeLocalDefaults` has observed the actual missing destination before adding settings and default opt-ins. The actual default-safety settings UI test passes. Theme-role structural regressions follow the shared renderer boundary and retain literal/opacity guards; these are not native contrast acceptance. Runtime failures must be distinguished from fixture/setup failures.                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Rendered presets/images, Reduce Motion and Reduce Transparency                                                                         |
| Companion persistence                     | `RestCompanionPresentationStoreTests` observed failures before implementing separate appearance/occurrence publication, fresh readback nonces, retry ordering, torn-read neutrality and byte bounds. Package runtime contracts pass. `RestScreenSaverPreferencesTests` observed failures for fresh isolated-defaults exchange and actual JPEG/PNG metadata before adapter implementation; valid acknowledged JSON size bounds and independent nonce/generation invalidation remain contracts. Source implementation composes module-specific defaults and header-only validation; runtime GREEN remains required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Module-specific system defaults and actual screensaver-process readback                                                                |
| Explicit companion setup                  | `RestScreenSaverInstallationTests` prepares isolated bundle metadata, request receipts, mismatch, rejection and scoped removal contracts; `testRestScreenOffersExplicitCompanionSetupAndSystemSelection` observed a missing install action before adding actual setup controls, without launching installer or preferences. Backend contracts observed the missing version/receipt/removal behavior before implementation; explicit path locals retain the same guards across source formatter versions; all native backend contracts and the setup-affordance UI test pass, while actual system actions remain separate                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Actual System Settings selection, version update/removal and host loading                                                              |
| Companion and handoff                     | `RestCompanionExportTests` observed behavioral failures before implementing bounded versioned privacy-safe exchange; `RestHandoffPolicyTests` observed failures before implementing monotonic idle gating, blockers, stale callbacks and fresh authority/time return barriers. `returnBeforeLaunchCompletion` observed the callback-ordering failure before correction; the barrier also owns a return arriving while launch completion is outstanding. Export and handoff policy package contracts pass; actual handoff remains separate. `RestScreenSaverBundleTests/bundledCompanionLoads` requires the actual embedded bundle, principal ScreenSaverView class, version and current test-host architecture; the native test observed a nil packaged URL before adding the target. The existing format/lint gates include companion source; release-source version checks retain app/widget/cask alignment and separately validate both companion configurations. Archive metadata references companion-specific version/build variables rather than app-wide override names, protected by a configuration regression. `verify-release-artifact.sh` requires the actual distribution companion to contain both arm64/x86_64 slices, validated headers/bounds, its own version/identifier and the approved signature/team. `verify-companion-architectures.test.mjs` covers universal formats and rejects thin, malformed, forged and overlapping slices. Actual universal artifact and lifecycle GREEN remain required. Preview/fullscreen lifecycle and actual host exchange readback remain required | Actual host readback, authentication, keyboard/VoiceOver and workspace restoration                                                     |
| Companion pixel decoding                  | `RestScreenSaverPreferencesTests` prepares real JPEG/PNG/HEIC dimensions and bounded rejection contracts for invalid bytes, unsupported GIF and encoder-valid images beyond the dimension cap. All three valid-format cases observed nil pixels after successful fixture encoding before the metadata-first bounded thumbnail implementation; runtime GREEN remains required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Actual saver-process rendering and resource lifecycle                                                                                  |
| Owned companion rendition bytes           | `RestBackgroundImageStoreTests/encodedRendition` prepares exact owned-byte export across imported JPEG/PNG/HEIC originals; all three valid-format cases observed nil bytes before the owned-path/bounded-reader/header implementation; unsafe-entry, byte and dimension rejection remain covered, with runtime GREEN required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Off-main app publication and actual saver-process image rendering                                                                      |
| Companion configured occurrence           | `SunriseModelLifecycleTests/companionNightWithoutWake`, `companionStableMorning` and `companionHasNoRemoteAuthority` observed nil local night/morning dates and wrong expiry before implementing configured-schedule selection; stable expiry and neutral/no-authority contracts remain covered                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Actual app/saver process agreement and clock changes                                                                                   |
| Actual companion process exchange         | `RestScreenSaverHostAcceptanceTests/testSelectedCompanionAcknowledgesAppPublications` is explicitly opt-in through `CURFEW_SAVER_HOST_ACCEPTANCE=1`. It requires two fresh host acknowledgements and restores the original presentation keys; a normal-CI skip is not evidence                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Curfew must be installed/selected through System Settings, and the real host/process path must be recorded during the reserved session |
| App companion publication                 | `RestCompanionPublicationTests` observed absent reads/writes/retries and stale-read entry before generation-guarded sequencing. Injected image caching, deduplication, retry, consent and disarming contracts use no real module. Normal app launch now composes module defaults and fresh acknowledgement; all injected publication contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Actual app lifecycle hooks and process readback                                                                                        |
| Companion session lifecycle               | `RestScreenSaverSessionTests` observed lifecycle/cache failures before implementing validated loading, fresh nonce/error retry, absolute frames, generation-only image cache and stopped/late-frame/restart behavior; session package contracts pass and synthetic image fixtures establish unit behavior only. The native view now composes the validated session with host-driven preference cadence and bounded pixels; actual process lifecycle/readback remains unverified                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Actual bounded pixel decoder and native preview/full-screen host lifecycle/readback                                                    |
| Shared companion scene bridge             | `RestCompanionSceneBridgeTests` observed visual/date parity failures before implementing copying from the validated export allowlist, image selection without a local filename, message consent and original/export/bridge parity across local midnight and Sunrise boundaries; visual bridge contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Actual image decoding, shared rendering and saver-host readback                                                                        |
| Sunrise settings status                   | `CurfewUITests/testRestScreenShowsWakeRequestStatus` prepares actual settings navigation and visible off-state reporting without enabling wake; status presentation remains pending actual native failure                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Real scheduled/helper/battery/error states and physical illumination are distinct                                                      |
| Sunrise model lifecycle                   | `SunriseModelLifecycleTests` prepares schedule-only model inputs, authority preservation, disabling/assertion cleanup, battery/error statuses and demo/default disarming using injected effects and private storage. Actual missing plans, cleanup and status transitions preceded implementation; all injected model contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Existing app clock/wake/settings hooks, live adapters and installed/physical acceptance                                                |
| Sunrise app coordination                  | `SunriseWakeCoordinatorTests` observed behavioral failures before initial status, deduplication, replacement, battery opt-out, cleanup retry and stale-completion implementation. `suspendedHelperCannotDelayIndependentDisplayDelivery` observed delayed local display effects before moving delivery ahead of asynchronous helper work; coordinator package contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Actual app lifecycle composition, installed helper and physical illumination                                                           |
| Private helper directory                  | `SunriseWakeDirectoryTests` prepares real temporary-filesystem ownership, private mode, ancestor trust, idempotence and unsafe-entry preservation contracts before directory implementation. Throwing directory reads are evaluated before boolean assertions. Two positive contracts observed unavailable errors before anchored no-follow preparation and ownership/permission/identity validation; positive and unsafe-entry contracts pass. The unique 0700 fixture uses the canonical user home; temporary observations are removed without assigning an unproven rejection cause. No privileged path or native power is used                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Root-owned fixed helper path and installed helper recovery                                                                             |
| Durable wake identity                     | `SunriseWakeJournalTests` observed actual reconstruction, atomic replacement and scoped-clear failures before implementing bounded descriptor validation, private atomic writes and unsafe-entry preservation. Journal package contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Root-owned parent composition, crash durability and a bounded FIFO regression harness remain separate                                  |
| Local Sunrise occurrence resolution       | `SunrisePresentationPlanTests` prepares schedule-only resolution, weekly gaps, hold continuity, deterministic owner/window identity and lead/battery policy contracts. A direct `WeeklySchedule` regression checks configured local times on DST transition days; actual nil occurrences and lock-time drift were observed before implementing schedule-only resolution. Direct transition-day unlock, daytime ordering and elapsed-extension rollover regressions observed eleven shifted-clock issues before the shared wall-clock correction and next-unlock-after-lock ordering; runtime GREEN remains required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Actual app lifecycle reconciliation and physical wake                                                                                  |
| App Sunrise RPC                           | `SunriseDaemonClientTests` prepares typed ISO date payload/echo, fractional wire precision, cancellation receipt, malformed/mismatched response, size bounds and distinct unavailable/rejected outcomes; native contracts observed unavailable errors before implementing bounded payloads, exact serialized echoes and positive cancellation. Tests inject transport; default Sunrise calls use the existing signed XPC route and deadline. All injected native RPC contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Real signed XPC connection, installed helper and lifecycle composition                                                                 |
| Sunrise independent of enforcement        | `SunriseScheduleIndependenceTests` observed helper-boundary failures for absent enforcement and unlimited account holds with a distinct presentation UUID. The helper now validates the requested presentation window independently; fixed-owner/bounded-interval rejection and unchanged restriction state remain covered. `SunriseDaemonServiceTests` accepts a distinct presentation UUID under a non-scheduled restriction and rejects expired/nonminute/oversized windows before effects; independent-schedule contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Installed signed-client authentication, current local schedule resolution and physical wake                                            |
| Native power boundary                     | `SunrisePowerIOTests` observed failures before implementing exact owner/date/wake validation, scoped cancellation, native error propagation, bounded timeout release, owned-ID cleanup and AC-only detection. Finite input rejection remains covered. Injected adapter contracts pass; dormant IOKit bindings remain physically unverified                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Actual IOKit ABI, installed helper and physical power acceptance                                                                       |
| Sunrise settings status                   | `CurfewUITests/testRestScreenShowsWakeRequestStatus` observed the missing accessible status before adding visible off and distinct coordinator-status messages. It never enables wake or launches a system service; corrected UI GREEN remains required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | Live helper states and actual monitor illumination                                                                                     |
| AC return during Sunrise                  | `SunriseDisplayDeliveryTests/externalPowerReturnRestoresHold` and `SunriseWakeCoordinatorTests/externalPowerReturnRestoresActiveDisplayWithinOriginalDeadline` observed missing assertion restoration after power returned before separating once-per-occurrence activity from resumable bounded holds. Original expiry, sticky dismissal, release retry and activity/cancellation deduplication remain covered; corrected delivery and coordinator runtime contracts pass                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Physical unplug/replug and monitor illumination remain separate                                                                        |
| Daemon Sunrise composition                | Existing `SunriseDaemonServiceTests`, `SunriseWakeSchedulerTests`, `SunrisePowerIOTests` and `SunriseWakeDirectoryTests` cover the authenticated operations, fixed ownership, durable recovery, native adapter and trusted storage composed by the executable. Optional storage failure does not replace enforcement authority. The executable/app reference the power adapter factory explicitly; hosted compilation passes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Installed signed helper, root-owned journal recovery and physical system wake                                                          |
| Display and system wake                   | `SunriseWakeSchedulerTests` observed failures before implementing injected durable journal/native-event contracts for replacement, rejection, scoped cancellation, restart recovery and AC-to-battery cancellation. Scheduler package contracts pass. `SunriseDaemonServiceTests` observed exported-service validation/cancellation/uninstall failures before implementation. `SunriseDisplayDeliveryTests` observed bounded activity/assertion lifecycle, replacement, battery and error failures before implementation. Helper/display policy contracts pass; actual native adapters remain required                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | API result, machine wake, illuminated monitor and visible rendering recorded separately on AC/battery                                  |

Keep the actual global combined audit without filtering or temporary diagnostics in the final shipping candidate. Isolated Foundation tests cannot replace app, screensaver-host, physical power or artifact acceptance.

## Continuous lockout and morning experience

The regression tests below are implemented. Isolated native tests exercise the actual host-store, sky, transition, and reveal-policy sources. Completion requires the full native model/unit suite to pass. UI execution and physical lifecycle acceptance remain separate requirements; compilation or isolated policy checks do not establish them. See [the implementation plan](internal/lockout-experience-plan.md).

| Behavior                        | Automated coverage                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | Additional acceptance                                                                                                                                                                          |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Stable display hosts            | `OverlayContinuityTests/retainsHostAcrossTicks`, `removesDisconnectedDisplay`, `preservesHostOnRearrangement`, `reusesTheSpacesWindow`; `DaybreakOverlayReconciliationTests/restWindowHasAccessibleTitle`, `restHostHasAccessibleName`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Typing/hold across ticks, monitor attach/remove/rearrange                                                                                                                                      |
| Midnight/session continuity     | `ReflectionGatingTests/pendingEveningSurvivesMidnight`, `overrideDoesNotCreateMorning`, `returnFromOverrideDoesNotRepromptEvening`, `duplicateSaveIsIgnored`; `RestSessionIntegrationTests` covers delayed holds, saves after midnight, day-off handoff and remote temporary release                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Active editing across midnight and morning                                                                                                                                                     |
| Sky and intentional motion      | Package `HorizonModelTests` (path, elevation continuity at curfew and unlock, weight ramps, moon phase, extension raises the sun), `HorizonFieldTests` (spec ramp table, 14 steps, sun and moon discs, reference renderer), `HorizonBandPhaseTests` (0.05 bands per second only while running); app `HorizonSkyModelTests`, `RestTransitionTests`, `ThemeConsistencyTests/atmosphericContrast`, `RestScreenSaverBundleTests/saverBundlesShaderLibrary`, `HorizonShaderLibraryTests` (checked-in library matches its source hash, loads and exposes `horizonSky`, missing library falls back to the CPU image), `HorizonSnapshotTests`; native contrast audit in `CurfewUITests/testRestScenesHaveReadableAccessibleControls` includes the opaque unlock-time status | Motion recording, interruption, long content, small/large displays, VoiceOver and Reduce Motion                                                                                                |
| Current scene on wake           | `RestDisplayLifecycleTests` (including interrupted-wake rearming, new-display coverage and independently reported display wake), `RestVisibilityTests`, `RestWindowVisibilityObserverTests/nativeVisibilityRequestsReconciliation`, `EnforcementReassertionWiringTests/wakeRefreshesCurrentTime`, `systemWakeWaitsForDisplayWake`                                                                                                                                                                                                                                                                                                                                                                                                                                   | Physical display/Mac sleep, authentication and unequal monitor wake                                                                                                                            |
| Native rest-window backing      | `RestWindowBackingTests/restWindowsHaveOpaqueBacking`, `warningsRemainTransparent` exercise the actual coordinator configuration for covering scenes and translucent warnings                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Native contrast audit and physical display-return acceptance remain required                                                                                                                   |
| Native rest modal accessibility | `RestWindowModalAccessibilityTests/restWindowsExposeModalAccessibility`, `warningAndTimerRemainNonmodal` exercise the actual rest-window factory/configuration and actual native getter offscreen                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | Full native unit acceptance, installed VoiceOver navigation, multi-display lifecycle and the unchanged combined audit remain required; AXModal alone does not prove workspace audit exclusion. |
| Native rest appearance          | `RestWindowAppearanceTests` exercises offscreen coordinator/window and actual hosting-view Dark Aqua inheritance under supplied Aqua and Dark Aqua, plus warning/timer preservation                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Actual light-fixture contrast audit and rendered light/dark native fit remain required                                                                                                         |
| Safe native review scenes       | `RestDemoTests` verifies disarmed wake/elapsed-time fixtures; `CurfewUITests/testReflectionTypingSurvivesClockTicks`, `testResolvingReflectionMakesRoomForTheQuietClock`, `testRestScenesHaveReadableAccessibleControls`, `testOverrideHoldSurvivesClockTicks`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Unsigned Debug fixture; authored UI test still requires native runner acceptance                                                                                                               |
| Optional Sunrise display wake   | `SunriseWakePlanTests`, `SunriseWakeSchedulerTests`, authenticated helper contracts and `SunriseDisplayDeliveryTests` cover owned scheduling, power policy and bounded cleanup                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Native adapters, installed helper, physical machine/display wake and visible rendering remain separate acceptance requirements                                                                 |

Morning atmosphere follows scheduled unlock. Sunrise does not imply release authority. Screenshots and injected notifications cannot prove physical power wake or authentication handoff.

The native real-scene contrast audit covers both reflection intros with opaque warm-white foregrounds and matching 18-point regular rounded typography. The recorded 14-point evening subtitle failure establishes the failing baseline for its typography correction; no source-string mirror test substitutes for rendered review or actual native acceptance. Verify text wrapping, hierarchy and the unchanged night/morning combined audit on the allocated local native runner before acceptance. Workspace and Touch Bar findings remain separate requirements, with no audit exclusions. Diagnostic scaffolding requires removal before final integration; the final real combined audit must report zero findings.

Appearance tests set only each isolated window's supplied appearance and never order windows onscreen or mutate application-wide appearance. Native appearance consistency is an independently meaningful requirement; the current contrast audit's cause remains unproven. Preserve the unchanged actual audit and its evidence.

The obsolete isolated unlock-label control, its unit/UI tests and its special Debug workspace launch condition are removed together. Production unlock helpers, actual real-scene host selection and the night/morning combined audit remain. Prior diagnostic results are retained privately and do not establish product acceptance. The removed control has no replacement probe or audit exclusion; rollback restores that diagnostic slice only.

Each original scene audit still attaches observed editor existence, enabled/hittable state and frame without adding waits or readiness assertions. These observations remain useful for the next allocated native run. Metadata collection can affect timing; a diagnostic green alone is not a permanent fix. Remove these remaining diagnostics before final integration and rerun the non-diagnostic combined audit.

Temporary issue observers attach the audit type, compact/detailed descriptions and the associated element's current debug description (or an explicit absent-element value). Every audit callback unconditionally returns `false`, so issues retain the SDK's normal recording/failure policy. Audit types, assertions and readiness behavior are unchanged; these observations cannot waive product acceptance.

Diagnostic collection saves `continueAfterFailure`, enables it only around each native audit, and restores it with `defer` on exit. Setup/isolation guards retain immediate-stop behavior. Audit issues still record failures; this scope only allows collecting subsequent issues and the morning state after recorded night findings. Execution errors propagate without catching or swallowing. A native abort is reported as such, and final acceptance still requires zero findings on non-diagnostic real scenes.

## Browser navigation ownership

The controller suite adds controlled asynchronous storage boundaries for newer
navigation, tab closure, superseded policy/request scans, session completion and
newly allowed destinations. Same-navigation and other-tab events are positive
controls. Parent cloud observed 46/46 baseline passes, then 48 passes and six
specific failures out of 54, with typecheck passing and no skips.

`web/extension/test/policy-delivery.test.ts` separately captures a policy response
before delaying delivery. Fresh review identified that this can expose a stale
session after a completed or started policy change. Parent cloud verified the
initial fix at 54/54, then 57 total with 54 passes and those three exact failures,
typecheck passing and no skips. The synchronous generation/in-flight guard was
added after that RED. Parent cloud then observed 57/57 GREEN, zero failures or
skips, and typecheck exit 0 on Node 24.20.0/pnpm 11.9.0 without reinstalling.
Final controller SHA-256 is
`a83493e59a0162ec9afb7528870b9c56bd59f4f14a0691a8e27daddcb527c790`.
Original tests and frozen dependency resolutions are
unchanged. No real Chrome, DNR installation, lock, grant or native acceptance is
established by these synthetic cases.

## Setup permission guidance

`scripts/user-docs.test.mjs` checks that setup, troubleshooting, and privacy
help name Device Control and Data Access, administrator authentication,
background recovery,
and background protection. The November 3, 2026 MacBook walkthrough verified
the macOS prompts and Curfew status after approval.
`EnforcementHealthTests.accessibilityGuidanceNamesCurrentAndOlderSettings`
checks the in-app repair message. Account-help tests distinguish the encryption
Recovery Key from sign-in recovery codes. These tests do not grant permissions or
establish behavior on other macOS versions.

## Paid launch readiness — 2026-10-29

`web/worker/test/purchase-flow.test.ts` sends signed webhook requests through
the real HTTP handler. New regressions cover delayed payment success after
an unpaid checkout, distinct-event checkout delivery preserving a renewed key,
late checkout delivery preserving canceled refresh-token state, and failed
renewal retaining the previous expiry. The first three failed before the
issuer fix; the failed-renewal case verifies existing behavior. Existing tests
continue to cover wrong-mode rejection before storage, unpaid/unrelated SKUs,
signature verification, invoice ordering, cancellation and inbox recovery.

`web/worker/test/transactional-flow.test.ts` exercises the public issuer and
real SQLite transactions for concurrent first delivery, rollback, read-only
conflicts, ABA/phantoms, refund ordering, invoice allocation, cancellation and
durable outbox retries and physical expiry of recovery secrets. The pinned SQL
formatter check executes the formatted migration and verifies exact record
column names. The macOS package-check job installs the same frozen issuer
dependencies as the dedicated payment job before running this SQL regression.
The capture regression still requires both exact unsigned Xcode flags while
accepting either YAML quote style emitted by the mandatory formatter.
`scripts/license-ledger-import.test.mjs` executes the
prepared SQL and checks signatures, provenance, readiness, private output and
closed-ledger retry safety. `storage-deployment.node.mjs` checks separate
explicit D1 identities and the scheduled outbox retry.

Actual sandbox checkout, receipt/inbox delivery, download, matching signed-app
activation, restoration and provider refunds remain separate from synthetic
fixtures. Sandbox end-to-end verification is sufficient payment acceptance;
production payment checks are read-only configuration review, with no production
test charge or real-purchase requirement. Ledger migration and release gates
remain separate in `Documentation/plus-activation.md`; verification does not
authorize provider activation, credentials, grants or production changes.

## Lockout bypass hardening

| Behavior                                   | Coverage                                                                                                            |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| Forged owner record                        | `EnforcementOwnershipTests/forgedOwnerIsIgnored`                                                                    |
| Focus, kiosk options, hide, display attach | `LockoutFocusControllerTests` with injected AppKit calls; `OverlayWindowConfigurationTests/lockoutWindowCannotHide` |
| Restored override clamp                    | `RuntimeRestartTests/unrecordedOverrideIsDiscarded`, `restoredOverrideIsClamped`                                    |
| Uninstall and rest-screen Settings         | `LockoutBypassGuardTests`                                                                                           |
| Quit veto                                  | `LockoutBypassGuardTests/quitVetoedDuringLockout`                                                                   |
| Supervisor during lockout                  | `AppSupervisorPolicyTests/lockoutDeadlineDisablesBackoff`                                                           |
| Override expiry warning                    | `OverrideWindowBehaviorTests/overrideExpiryWarnsBeforeRelocking`, `earlyOverrideKeepsScheduleCountdown`             |

Real activation, presentation options, display attach, and logout/restart
behavior need a signed lockout run on an isolated Mac.

## Background recovery after clock corrections

`AppSupervisorPolicyTests.backwardClockDoesNotStrandRecovery` proves that a
backward wall-clock correction retains only the remaining retry delay, rather
than postponing recovery until the previous wall time returns.
`backwardClockKeepsLaunchCoalescing` proves that a correction cannot launch a
second app while the first launch callback remains outstanding. Existing tests
retain the bounded crash backoff and stable-operation reset coverage. These
package tests neither launch the app nor alter the host clock. Physical clock,
startup, restart and permission acceptance remain in the signed background
supervisor gate in `Documentation/RELEASE.md`.

## Worktree preparation

`./bootstrap worktree plan --json` validates workspace discovery and rejects
conflicting nested lockfiles. `./bootstrap worktree prepare --json` exercises
the pinned dependency setup for the root shortcuts, frontend, backend and native
targets. `./bootstrap worktree check --json` verifies the resulting local state.
These checks establish checkout readiness, not signed-release acceptance.

## Formatting toolchain

`scripts/swiftformat.test.mjs` verifies that the format gate ignores unpinned
global executables, rejects mismatched download and cache bytes before
execution, and forwards CLI arguments and failure codes through a verified
official executable. CI and release checks use the same wrapper as local
formatting. `.hypertext/formatter-tools/test_swift.py` verifies stdin formatting,
invalid Swift rejection, offline missing-cache failure, and existing style config
without changing working source files.

`scripts/landing-contract.test.mjs` compares the staged formatter's Astro pin
with the installed shared preset's own dependency. This keeps normal landing
formatting and commit formatting on the same parser release without introducing
another independently maintained version constant.

## Formatting on commit

The native adapter tests exercise pinned-tool stdin formatting and reject tool
failures without returning replacement source for the index. Commit-hook acceptance must
use a real isolated commit with both staged and unstaged edits to the same file,
then verify the committed formatting, retained working changes, and existing
commit-message wrapping. Failure cases must leave the original index intact.
Repository setup must prepare tools before the first commit; commit hooks must
never download or install dependencies. Generated deployment outputs remain
covered by their generator consistency checks.

## Studio app namespace

`AppNamespaceTests` covers signed-client identity, inherited flavor isolation,
stable preferences, development widget groups, the new production widget snapshot
group, the historical activity migration source, and old/new ownership records
with cross-flavor rejection. `DaemonIdentityIntegrationTests` verifies exact
team and client-role requirements. The native `PrivilegedDaemonProtocolTests`
contract pins the Studio team and the new production app ID. Existing release
candidate, configuration and
profile tests bind the new production app/widget IDs, require both profiles to
authorize the new production snapshot group, retain legacy Keychain access, and
preserve updater trust. Full native CI and an actual signed installation
must still prove platform permissions, Keychain access, helper replacement,
widget access, saved data and update behavior.

`scripts/enforcement-ownership-identity.test.mjs` compiles the real ownership and
filesystem implementations on macOS into an unbundled executable, then verifies
canonical production and development identities and release of their temporary
ownership records. `EnforcementOwnershipTests` uses canonical identities for
current-build fixtures; legacy identity compatibility remains in
`AppNamespaceTests`. This fallback does not migrate storage, credentials, helper
registrations or signed artifacts; rollback changes only the absent-metadata path.

## Shared native scheme

`scripts/xcode-package-layout.test.mjs` requires the documented `Curfew` scheme to exist in a clean checkout, include both test targets, and reference target IDs present in the project. The new check and an isolated Debug build failed with the shared scheme absent before the configuration was added. The explicit scheme removes dependence on Xcode automatic scheme generation and local suppression settings. Upstream CI can generate a scheme automatically; this checkout had suppressed that generation.

## Copy, permissions, and Settings

- `Settings shows one category at a time and keeps permission and shutdown consequences visible.`
  - `SettingsSectionTests/sectionSet()` checks the nine labels and existing route identifiers.
  - `GettingStartedCopyTests/localAISetupCopyIsTruthfulAndPlain()` checks local AI setup and its order without account controls.
  - `CurfewUITests/testSettingsShowsOneCategoryAtATime()` checks navigation and collapsed process lists.
  - `testGeneralHelperFailureFitsMinimumWindow()` and `testGeneralPermissionFailureFitsMinimumWindow()` failed before the setup action moved into the fixed Protection heading. They require it to stay within the minimum 760×520 window.
  - Existing browser-action regressions remain in `CurfewUITests`; the merged native page retains their identifiers.
  - `DestinationSnapshotTests/testRenderSettingsCategories()` captures all nine pages at 900×680 and Protected Work at 760×580.
  - `DestinationSnapshotTests/testRenderPresenceReminderControls()` captures active reminder controls at 760×580 without opening the camera.
  - `DestinationSnapshotTests/testRenderShippingSettingsIntegrations()` checks the production feature gates at 900×680 without starting integrations.
  - Live October 20 and October 23 checks reached all nine categories and verified arrow keys, privacy disclosure, control labels, and a reversible stepper change. All five focused Settings UI tests pass after repairing the generated runner’s resource signature. The full UI suite and spoken VoiceOver remain unverified.
  - `LiteralCopyTests/presenceIntroductionNamesTheCameraLimit()` checks the concise camera explanation.
  - `LiteralCopyTests/localAssistantSummaryNamesDataAndLimits()` checks readable data and lockout limits before enabling local AI access.
  - `GettingStartedCopyTests/localAISetupCopyIsTruthfulAndPlain()` also checks the full authority explanation retained in its disclosure.
  - `DestinationSnapshotTests/testRenderSettingsDetailsAndDarkAppearance()` captures expanded warnings, camera privacy, and process editors, dark appearance, and disabled reminder values.
  - `settings-ui.md` records the retained bindings, permissions, feature gates, enrollment state, and rollback.

The October 23, 2026 rebase preserves upstream app identities, signing configuration, setup routing, account recovery, and the pinned formatter. Post-rebase validation passed 998 Swift Testing cases and 96 XCTest cases, all 134 package tests, 187 repository checks, formatting, strict lint, and all 69 extension tests. Extension typechecking and a production-mode build with the test identity pass; this does not establish Web Store publication identity. Local website validation is blocked by private Studio package authentication after authenticated and offline install attempts. The Settings help regressions failed before replacing removed category names and now bind warning, shutdown, account, and integration routes to their current controls. The unsigned UI runner initially died before bootstrapping. Repairing its generated resource signature allowed five focused Settings tests to execute; all five pass after the minimum-window layout fix. This ad-hoc test artifact does not establish signed app acceptance. `CopyDeckTests/testOverrideInstructionsMatchTheConfirmationPolicy()` failed before the five-minute override wait was restored to shared copy. `PresentationStateTests/canonicalSync()` checks the enrollment gate at its Account-page location.

## Update retry and first-run instructions

The browser acceptance case `homepage download links use the installer availability
page` checks every rendered Mac download link, including the shared footer.
It rejects a direct link to an unpublished GitHub release.

`CurfewUpdaterTests` covers initial unavailability, availability changes,
in-flight duplicate denial, and retry after Sparkle releases the check.
`scripts/user-docs.test.mjs` checks seven-day review, the explicit schedule and
remote-only choices, and current settings destinations. Signed Mac acceptance
must still exercise the actual Sparkle error, cancellation, retry, and update
installation with the release feed; injected availability is not feed proof.
`landing/tests/unit/design.test.mjs` checks the homepage download destination
and pre-release availability; the browser suite checks its keyboard access.
Both suites also cover the app's Plus anchor and visible purchase availability.

## Purchase restoration entry

`CurfewUITests/testPurchaseRestoreAndManualActivationAreReachable` rejects a
manual key, opens a fresh restoration sheet, and checks that the activation error
is absent before any restore request. It also checks empty-field validation and
cancellation without sending mail. `scripts/user-docs.test.mjs` covers the app
activation and inbox restore paths, manual fallback, offline boundaries, and
product support contact. Real email delivery and signed-app handoff remain
separate provider acceptance checks.

## Native wake-failure regression timing

`NativeAccountSyncTransportTests.testPollClearsAnOverrideWhenWakeStatusFails`
waits for the override-cleared and offline callbacks with a deadlock guard,
then checks the inverted healthy-state expectation. That expectation stays
active throughout the positive wait. Pending operations finish before the
network fixture is removed; installed sync behavior is unchanged.

## Native reconnect regression timing

The ordinary `CI` workflow runs the full app-host suite, Debug/Release builds
and all existing UI/screenshot acceptance on isolated ARM64 `macos-26` images,
matching the signed-candidate lane. This avoids Intel test-host preparation
failures and an IconServices crash that stalls system Apple-menu accessibility
snapshots before app-window inspection. `scripts/xcode-package-layout.test.mjs`
guards both native lanes, complete test selectors, build/capture commands and
architecture-specific cache. The images support the macOS 26 deployment target.
The DerivedData key and restore prefix include `runner.arch` so Intel and ARM64
artifacts cannot share a cache. `actionlint` validates the workflow; actual
hosted completion, rather than successful queueing, establishes acceptance.

The website acceptance cases `home leads with the product and keeps policies
in the footer at 1920px`, `390px`, and `320px` independently check layout,
keyboard navigation to Terms, and the link to policy history in all three
browsers. Each viewport has its own ordinary test deadline and failure report;
slow navigation in one viewport cannot consume the next viewport's budget.
The assertions, browser coverage and per-case timeout remain unchanged.

`NativeAccountSyncTransportTests.testReconnectIgnoresFailureFromThePreviousPollingSession`
waits for the new-session health callback with a deadlock guard, then checks the
inverted old-session failure expectation. That expectation remains active
throughout reconnection. The test no longer imposes a 200 ms positive-health
deadline on loaded runners; production generation checks are unchanged.

## Production publication

Website publication uses the ordinary Astro/browser checks and native `cf`
build/prebuilt dry-run described under website hosting configuration. Existing
Worker regressions cover docs proxy behavior, credential isolation, account
handoff and public domain routing. Production provider, canonical URL, account
entry and real signed-feed acceptance remain required after cutover; local
fixtures do not establish those outcomes.

`landing/tests/unit/site-worker.test.mjs` verifies the production account fallback
uses the configured canonical portal, permits plain preview navigation, rejects
the retired portal, and returns a noncached 503 on same-origin route overlap.
Query-bearing navigation, Authorization headers, and write bodies stay outside
the redirect path. Existing staging delegation and legacy-domain tests retain
service, credential, and retirement isolation coverage.

`scripts/release-profiles.test.mjs` covers exact production profile identity,
expiry/distribution/capability rejection, target-specific archive/export mapping,
private installation, existing-file preservation, and digest-checked cleanup.
Issued-profile acceptance requires the actual signed/notarized candidate.

`scripts/website-artifact.test.mjs` verifies retained static identity, alternate
configuration, changed assets and rejection of obsolete Pages runtime files.
`scripts/publication.test.mjs` covers signed candidate/site identity, owner
acceptance freshness, successful source workflows, changed main/tag protection,
release asset reuse/conflicts, website TLS/maintenance admission, live feed and
redirect verification, private receipt permissions/hash binding, draft asset
readback, and native build/prebuilt publication using the exact prepared assets.
The workflow-step tests define test-only shell functions for GitHub CLI and
hosting commands, with a restricted executable path and isolated CLI config;
they assert the workflow outputs and deployment arguments without executing
real provider commands or relying on temporary-file executability.
These checks do not replace actual signed Mac, provider, assistant, billing,
licensing, mail, update, or production browser acceptance.

## Website domain preparation

Frontend Worker identity, assets and bindings use shared configuration and native
deployment; managed Custom Domains use separately approved native API administration.
Recovery uses native versions and recorded domain/route/DNS reversal, as described
in `website-domain-preparation.md`, without a Pages dependency or fixed delay.
`scripts/deployment-config.test.mjs` covers the configuration contract and refuses
production credentials in PR website validation. Provider status, public DNS
and live TLS must establish activation; unit tests do not prove infrastructure
or production cutover. Existing account/service hosts remain independently owned.

## License deployment configuration

`scripts/deployment-config.test.mjs` covers approved artifact loading, mismatched
hash/commit, missing artifact/environment, production/staging origin isolation,
immutable resolved endpoints, and CI
coverage. `web/worker/test/deployment.node.mjs` evaluates the real cf config with
an alternate domain, preserving Worker/account/KV identity while rejecting
unapproved or tampered builds. `web/worker/test/domain.test.ts` covers health
provenance headers with the unchanged health payload and legacy retirement.
CI runs Worker tests/typecheck and cf build followed by a prebuilt dry-run.
Actual license issuance, refresh, webhook delivery, and retained signing-key
behavior require live acceptance at cutover.

`web/worker/test/discovery.node.mjs` creates an enclosing test configuration
that refuses to load, then runs the actual license test discovery. The license
project must select its own behavior tests and ignore the parent configuration.

## Public legal policies

`landing/tests/unit/legal.test.mjs` checks official contact, notice dates,
consumer and adult purchase requirements, renewal refunds, local MCP data
categories including activity/device attribution, product contact roles, deletion
disclosures with deployment-independent sweep cadence, and native
history routes. Website acceptance tests exercise current and prior routes,
compatibility aliases, refund/contact links, and notices at desktop and mobile
sizes. Existing site checks cover Astro, lint, format, and built output. Native
behavior is unchanged. Local checks do not prove deployed policies, mailbox
operation, account notice delivery, or production retention sweeps. Rollback
restores the prior publication while retaining the archive and accrued rights.

## Connect a Mac over SSH

- `HeadlessAccountOAuthTests/testSignInWithoutWindowProvidesAuthorizationURL`
- `HeadlessAccountOAuthTests/testOrdinarySignInWithoutWindowFailsBeforeOfferingURL`
- `AccountOAuthProcessLockTests/testAnotherProcessBlocksSignInAndCrashReleasesTheLock`
- `AccountOAuthProcessLockTests/testLockRefusesSymlink`
- `AccountOAuthProcessLockTests/testLockRefusesDirectoryOwnedByAnotherUser`
- `AccountOAuthProcessLockTests/testLockRefusesWorldWritableDirectory`
- `AccountOAuthProcessLockTests/testSeparateAuthenticationSessionsAreSingleFlight`
- `AccountCheckpointIdentityTests/testClearingEnrollmentAlsoClearsPendingHeadlessActivation`
- `AccountCheckpointIdentityTests/testInterruptedActivationIsRetainedUntilEnrollmentIsCleared`
- `AccountCheckpointIdentityTests/testReadyEnrollmentDiscardsActivationForAnotherIdentity`
- `HeadlessEnrollmentAdoptionTests/testForgedNotificationCannotAdoptAnotherIdentity`
- `HeadlessEnrollmentAdoptionTests/testInterruptedCleanupConsumesMarkerWithoutReplacingAnEnrolledDevice`

## Cross-browser account callback

`AccountOAuthHandoffTests` exercises the native custom-scheme continuation's
exact scheme, host, path, state, parameter cardinality, and canonical HTTPS
mapping without launching an app. `AccountOAuthHandoffRouterTests` exercises
pending-state consumption and Docket isolation in the app-host router. A
signed Studio Dev app and real browser remain the acceptance check for URL
delivery; neither suite substitutes for that live handoff.

## Safe release candidate policy

`scripts/release-candidate.test.mjs` checks candidate-only tag permissions,
public-retention approval, unsigned quality checks versus signed archive, Studio
identity, browser-host packaging, real Ed25519 update signatures, and evidence
substitution. `scripts/release-configuration.test.mjs` binds existing source inputs,
resolved production feed, public key and commit; a new domain is rejected.
`release-entitlements.test.mjs` requires matching exact published 0.0.16 consumers.
Actual signed/provider/device and production acceptance remain separate gates.
The credential-cleanup workflow regression executes the actual cleanup script on
synthetic files, with only the external Keychain command replaced. Successful
cleanup removes all three fixtures; Keychain failure stops before upload and
retains the fixtures. It also requires immutable upload action pinning and
success-only ordering. This does not simulate signing or notarization success.
The workflow-order regression requires the Developer ID import and temporary
keychain to occur after unsigned quality checks and before the signed archive;
those checks cannot receive certificate material through step environment.

## Local observed enforcement status

`CurfewObservedStatusTests` covers owned lock state, disarmed and cross-flavor
standby state, a real atomic-file round trip, stale expiry, and coalesced
publication. Reviewer-driven tests also cover a live owner's priority over a
standby process, degraded lock health, and hours-based countdown mode.
`StatusCommandTests` checks that the CLI JSON formatter cannot turn a disarmed
schedule prediction into a reported lock. `CurfewMCPAccessTests` invokes the
actual local status and countdown handlers against a persisted disarmed
observation; neither may report an unlock deadline or minutes. The MCP handler
also preserves an observed hours trigger/mode. Each new package test
was run red before the corresponding production change. `DisplayClockTests`
uses an injected temporary store to check that the disarmed native model
publishes `unknown` and that maintenance pause replaces an armed snapshot with
unavailable status; other hosted tests cannot write the live status file.
The native regression built headlessly but must run in hosted CI, not on the
user's active desktop. Signed installed CLI/MCP read-only verification remains.

This is advisory status, not lockout authority. A stale app expires after 60
seconds; a stopped writer is rejected immediately. The app logs mirror write
failures and marks degraded protection unavailable instead of claiming a healthy
lock. No coordinator payload or daemon command
schema changes. Removing the mirror/readers restores prior local-only status
behavior; the separate remote device report and durable enforcement remain.

## Daybreak test-window lifecycle

`DaybreakOverlayReconciliationTests` checks that the borderless morning window
accepts keyboard focus and a tick preserves the form view. The first two
hosted parallel runs crashed before finishing all tests. The diagnostic serial
run completed 1,004 tests and isolated the two SIGSEGV failures to this suite;
its crash report faults in `objc_release`. Test windows now leave the screen
with `orderOut(nil)`, matching `OverlayCoordinator.hideDaybreakWindows`, rather
than calling `close()`. The next full hosted suite must pass with the normal
parallel setting; a build-only result is not enough. The separate CI UI-capture
job and the installed app are not used as unit-test hosts.

`NativeAccountSyncOverrideCadenceTests.testOverridePollingContinuesWhileWakeStatusHangs`
now proves event order: a wake-status request is observed and its response held
pending, then two subsequent override polls are observed. Hosted CI
38469181460 is the failing-first evidence for the old 150 ms wall-clock wait;
1,005 other native tests passed. The new expectation deadline is a bounded
deadlock guard, not an override-poll performance assertion. A passing hosted
full suite is still required.

## Renewed account connection handoff

`AccountOAuthBrowserLifetimeTests.testLateBrowserCompletionCannotEndTheNextSignIn`
starts a replacement sign-in through the real enrollment service, delivers a
late cancellation from the first browser, and verifies that the replacement
receives only its own browser result. The browser seam prevents an operating
system sign-in window from opening during this regression. Attempt identity is
cleared before browser cancellation so completed sign-ins also ignore the
browser's subsequent cancellation callback and do not log a false failure.

`NativeAccountSyncTransportTests.testPollClearsAnOverrideWhenWakeStatusFails`
awaits a complete reconciliation and checks override removal, offline reporting,
and absence of a healthy notification. Its callback assertions do not impose a
200 ms network deadline. Transport fixtures use temporary inbox, results, and
enrollment stores and mark in-memory grants for their current deployment, so
they never inherit installed-app state or simulate an unrelated domain move.
The separate
`NativeAccountSyncOverrideCadenceTests.testOverridePollingContinuesWhileWakeStatusHangs`
retains coverage of independent override polling while wake I/O remains pending.
Native OAuth presentation and browser failures use the existing `account-oauth`
log category with only error domain and code; they do not change sign-in behavior
or justify new account, recovery, or lockout setup.

`AccountStatusSyncTests.testTerminalRejectionCannotPublishOrRestartUntilReauthorized`
checks that rejected credentials stop status publication and cannot be
reactivated by an ordinary start; only the explicit successful same-account
reauthorization restarts the transport. The pending-encryption recovery test
requires the rejection to remain visible until that reconnect. No account
secret or wire format changes. The installed Mac must still demonstrate a
fresh online report; an isolated test pass alone is not acceptance.

`AccountStatusSyncTests.testAccessDeniedRequiresManualReviewBeforeRetryingSavedEnrollment`
checks that ordinary startup cannot resume a coordinator-denied device, while
an explicit retry can recheck the existing enrollment and retain encrypted
pending changes. `testAccessReviewCannotBypassRequiredSameAccountSignIn`
keeps that retry from clearing a missing-credential rejection. The account
status copy directs the owner to restore access first. Hosted app tests and
the signed installed Mac still need to confirm the visible recovery action;
these tests do not grant device access or exercise remote locks.

`AccountLifecycleWiringTests.invalidWakeUpdateKeepsAccountTransportActive` and
`remoteReleaseWriteFailureKeepsAccountTransportActive` cover non-authentication
rejections at their actual app-model call sites. Invalid or stale wake data and
a failed local release write must fail closed for those updates without
discarding still-valid account credentials, status publication, or inbound
remote-command delivery. A credential rejection remains a separate terminal
condition requiring same-account sign-in.

`PrivilegedDaemonWiringTests.displayTickRetriesUnavailableHelper` checks one
read-only helper status retry from the disarmed display clock and no repeated
RPC on the next tick. The retry is single-flight, limited to an enabled helper,
and skipped during installation, maintenance, and repair. No new privilege or
authorization prompt is required. If a signed update regresses helper health,
roll back the app without replacing or clearing the daemon's durable state.

`AccountLifecycleWiringTests.disarmedEnrollmentPublishesStatusHeartbeat` checks
that an enrolled, disarmed Mac's display tick uses the existing bounded account
publication path, sends an `unknown` enforcement phase rather than its schedule
forecast, and does not arm enforcement or publish again on the next tick. The
`disarmedEnrollmentSuppressesHeartbeatDuringMaintenance` companion protects
the helper-repair pause from a misleading online report. The
coordinator's two-minute online window and signed installed-app behavior remain
separate runtime acceptance checks; no lock command is part of this test.

`NativeAccountSyncTransportTests.testLocalEligibilityWriteFailureDoesNotRequireAccountSignIn`
reproduces a failed local eligibility-snapshot write after valid enrollment. It
requires a retryable offline signal, not a credential-rejection callback; the
coordinator POST remains blocked until the local snapshot can be saved.
`testStatusPublicationRetriesAfterLocalStorageRecovers` verifies the next
attempt persists that snapshot before POST. A missing enrollment stays terminal
and a malformed, oversized, or unsafe entry produces a distinct invalid-identity
error rather than an endless offline retry. The headless CurfewKit
`RemoteCommandEnrollmentStoreTests` checks these permanent read boundaries,
while a temporarily unreadable regular record keeps the open error and retries
after permissions recover. The native
`testMissingLocalEnrollmentDoesNotOfferImpossibleSignInRetry`,
`testCorruptLocalEnrollmentNeedsDeviceRepairInsteadOfOfflineRetry`, and
`AccountStatusPresentationTests.missingLocalEnrollment` forbid the unusable
sign-in CTA and require distinct device-repair copy. Settings links directly to
Curfew support; native accessibility of that link remains a rendered UI check.
This is an isolated filesystem and transport test, not a live lock or
recovery-code flow.

`NativeAccountSyncTransportTests.testRejectedRefreshTokenRequiresSignInInsteadOfReportingOffline`
exercises the real transport's rejected refresh response. It requires a
sign-in-required callback and excludes a later offline callback; the terminal
event drives the assertion, with timeout only guarding a hung test.

`AccountStatusSyncTests.testRenewedCredentialsReconnectRejectedTransportWithoutLosingPendingChanges`
reproduces the rejected-but-active engine and checks a fresh connection plus
preserved pending encryption. The maintenance-paused regression prohibits
resuming during repair. Both run against the production engine in the existing
hostless harness, with an injected transport; only its production default
initializer lives with the native adapter. `ReadyAccountReauthorizationSafetyTests`
checks explicit success and cancellation outcomes; these app integration tests
run in isolated CI, not by launching a test app on the user's desktop.
Installed success requires fresh Codex device status, not merely passing tests.

CI 38355685931 passed 998 native cases and failed the existing root-key health
test because its offline callback did not arrive within 200ms on the loaded
runner. That test now awaits the actual native reconciliation operation and
asserts offline, no healthy callback, and an unhealthy peer-key channel. It does
not increase a timeout or replace the transport with a simulated result.

## CI action version assertions

`scripts/release-entitlements.test.mjs` checks that failed CI checks preserve
`build/CurfewTests.xcresult` as `curfew-unit-test-results`. Its action reference
accepts numeric major, minor, and patch tags so pinning `v7.0.2` does not reject
the unchanged diagnostics contract. Run `node --test scripts/*.test.mjs` for
this test-only correction; hosted native CI remains separate acceptance.

## Background protection reconnect and disarmed reporting

`HelperRepairIntegrationTests.installationChecksConnection` reproduces an
installation returning while the connection stays unavailable. It failed before
the installation action was made to await connection verification. General and
Connections now invoke that same asynchronous installation action. The hostless
suite now passes 76 tests. Live installed helper connection was verified through
both the app and launchd after the user's repair on October 12 at 22:53 Pacific.

`HelperRepairIntegrationTests` reproduces admission refusal pausing enforcement
and a new arm RPC racing asynchronous admission. Both failed before correction.
`DaemonRegistrationRepairTests` covers ordered replacement, failures,
cancellation, and concurrent attempts. `DaemonMaintenanceAdmissionTests` checks
independent deadlines, binding, malformed data, and mixed control formats.
`AccountStatusPublicationLedgerTests.disarmedScheduleIsNotAnEnforcedLock` failed
on phase and both deadline fields before the publisher correction.

The existing hostless app harness passes 75 tests without UI, and the shared
package suites pass. Strict lint, formatting, and signed StudioDev build pass.
The repository's old format command names absent Sources/Tests directories;
validation uses the actual CurfewKit/Sources and CurfewKit/Tests paths instead.
Full hosted app tests remain assigned to isolated CI. Actual administrator
prompt and installed helper registration acceptance remain separate: the first
installed attempt exposed duplicate authopen prompts and registration error 1.
The authorization update uses one exact-file read-only context per repair with
fresh reads on both inspections; it never persists authorization or file state.

## In-progress event-driven account sync

CI 38309791533 failed `testPollPublishesDaemonResultBeforeFetchingMoreCommands()`
with two result POSTs instead of one, and both cadence regressions with requests
outliving fixture teardown. Connection-local successful-result suppression,
challenge-boundary cancellation checks and awaited fixture session invalidation
address these failures. The same assertions remain intact; hosted GREEN is pending.
CI 38310819506 reproduced the new same-test receipt-removal case: commands were
fetched without re-uploading the result or obtaining a fresh candidate. Receipt-
aware suppression now invalidates when the exact candidate disappears/changes.
The cadence missing-handler failure also requires construction-time handler
snapshots, not merely waiting for session invalidation. Final hosted GREEN is open.
CI 38311757940 passed receipt retry and cadence tests; its sole failure was
`testSharedResultRetryUsesAlreadyRotatedCredentials()` reading a cleared general
transport handler. The general fixture now also snapshots at construction,
retaining the same missing-handler assertion and rotated-token event expectations.
CI 38312352269 still failed missing cadence and transport handlers. The new
`testFixtureShutdownWaitsForCanceledOwnedOperationToUnwind` exercises explicit
joining of a canceled owned refresh rather than equating cancellation with
completion. Async fixtures join currently registered operation handles before
releasing dependencies; the mid-test reconnect race remains immediate.
CI 38313551603 retained failing cadence assertions and traced their requests to
the previous invalidated session. Per-session fixture binding now preserves that
ownership and cancels late requests; missing setup remains an assertion. Both
existing cadence regressions must pass on the final head, without timeout changes.
All cadence regressions passed on CI 38314500184. Its sole general-fixture
missing-handler failure extends session binding to that fixture as well, with
XCTest teardown cancellation and an explicit session-local behavior replacement
for the reconnect race. Full hosted GREEN remains required.
Request/session lifecycle tracing retains missing-handler assertions and supplies
the missing caller attribution. This does not prove driver socket quiescence.

`CurfewKitTests/AccountStatusPublicationLedgerTests` covers acknowledged unchanged
heartbeats, a fresh publication attempt after the 60-second heartbeat interval,
in-flight coalescing, failed-send retry, failed intermediate states,
late success/failure fencing and every existing enforcement-report field. The
new due-heartbeat regression failed before the ledger fix and passes after it.
The headless package suite passes; this is publication policy evidence, not installed
socket or remote-command acceptance. The app-hosted
`NativeAccountSyncTransportTests/testUnchangedInFlightHeartbeatKeepsEligibleStatusVersion()`
failed on CI run 38301226012 with actual eligible version18 instead of17 before
the ledger was connected and passed on CI 38302226143. That run exposed the
late-response fixture using two semantically identical frames; it now changes
phase while preserving the ordering assertions.

`AccountSyncReconciliationScheduleTests` executes 86,400 monotonic seconds and
checks the 2,304 protected-read idle budget, independent hung channels, coalesced
dirty follow-ups and failure backoff that hints cannot bypass.
`AccountSyncSocketLifecycleTests` covers handshake/half-open deadlines, healthy
pong backoff reset and terminal revocation. `AccountSyncSocketTests` runs the
actual asynchronous connection consumer through an injected network boundary:
first-pong handshake deadline (observed RED, then GREEN), hint/pong distinction,
terminal closure and late-open cleanup. These do not simulate installed acceptance.
`NativeAccountSyncOverrideCadenceTests/testOldSocketRefreshRejectionCannotStopAReplacementConnection()`
failed on CI 38304524293 with generation2 instead of1 before the reviewed fence
was restored. The existing rejection fixture now expects one terminal callback,
since all channels stop instead of repeatedly reporting the same failure.
Socket consumer deallocation and explicit reconnect, plus scheduler restoration,
have observed headless RED/GREEN coverage. Native wake/path notifications are
connected without foreground behavior.
`NativeAccountSyncTransportTests/testStatusPublicationRefreshesExpiredCredentialsInsteadOfStoppingSync()`
failed on CI 38305592933 before status retry integration. That run passed the stale
socket-refresh generation regression. The fixes now use shared refresh retry,
owned-task cancellation and cancellation checks before HTTP/credential writes.
Socket restoration preserves failure backoff with observed headless RED/GREEN
coverage. Final native CI must verify the status retry and refresh ownership.
Full native consumer CI, native lifecycle adapter runtime proof,
installed acceptance and actual indexed-write counts remain open.
No local app-hosted test execution.

`NativeAccountSyncTransportTests/testScheduledCommandsWaitWhileResultPublicationFails()`
exercises the production scheduler with a real local pending result and a failed
HTTP result response. It requires no command GET while the result is unreported;
CI 38307577571 observed multiple forbidden command GETs, but the inverted
expectation crashed on over-fulfillment. Its failure reporting now runs on the
main actor without over-fulfillment exceptions; CI 38308503697 then reproduced
the forbidden fetch as a clean assertion failure before shared publication wiring.
`testScheduledCommandFetchWaitsForSharedResultReceipt()` checks one shared POST
and receipt recording before command fetching. `testSharedResultRetryUsesAlreadyRotatedCredentials()`
checks concurrent result/command retry after another channel has rotated tokens.
The retry test gives each simulated network callback a three-second hosted-CI
window; a missing callback or wrong event order still fails. This changes test
tolerance, not transport behavior, and can be rolled back if it masks a measured
runtime delay. Both success cases and the full native suite require hosted GREEN
before shipping.

`NativeAccountSyncTransportTests/testStalePollCannotStartAnOperationAfterDisconnect()`
requires stale reconciliation to return before invoking its operation, independent
of network fixtures. CI 38308319780/38308503697 observed one operation instead of
zero before the entry fence. CI 38307160113 exposed nil URLProtocol
handlers after teardown; its status-refresh and cadence tests did not pass.
The shared HTTP fixture now cancels queued delayed responses in `stopLoading()`;
missing-handler failures remain assertions, reported on the main thread with
the request path. Already-running callbacks may finish during cancellation.
No timeout budgets were increased. Full hosted verification remains pending.

The background-enforcement change maps to these regression suites:

| Behavior                                                                                       | Automated evidence                                                                                                                         | Signed acceptance                                              |
| ---------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------- |
| Closed ordinary windows retain enforcement and reach lockout                                   | `BackgroundLifecycleTests.closedWindowsReachLockout`, `BackgroundEnforcementTests`, `BackgroundServiceTests.windowClosureDoesNotTerminate` | Closed-window and lockout screenshots                          |
| Quiet recovery, one launch in flight, capped retry, healthy reset                              | `AppSupervisorPolicyTests`, `BackgroundServiceTests`                                                                                       | Quit, Force Quit, concurrent launch, login                     |
| Approval and failed registration retain legacy recovery                                        | `BackgroundServiceTests`                                                                                                                   | Login Items approval and revocation                            |
| Grant/usage restoration precedes evaluation, rollover, failed writes                           | `RuntimeRestartTests`, `EnforcementRuntimeStateStoreTests`                                                                                 | Relaunch with valid grants                                     |
| Unregister precedes cleanup and development preserves production                               | `BackgroundServiceUninstallTests`                                                                                                          | Signed unregister and no recovery                              |
| Wake evaluates elapsed curfew immediately                                                      | `BackgroundLifecycleTests`                                                                                                                 | Wake after deadline                                            |
| launchd locates its enclosing bundle independently of relative service argv                    | `SupervisorBundleLocationTests`                                                                                                            | Bundled signed helper remains running                          |
| Uninstall cannot rearm lockout on activation or wake                                           | `BackgroundLifecycleTests.uninstallStopsEnforcement`                                                                                       | Quit after successful cleanup                                  |
| Homebrew unregisters before quit/removal and aborts on refusal                                 | `Tests/Packaging/cask_uninstall_test.rb` through `brew ruby`                                                                               | Cask uninstall and upgrade                                     |
| Replacement builds register after explicit package unregister                                  | `BackgroundServiceTests.unregisterAllowsUpgradeRegistration`                                                                               | Cask upgrade/reinstall                                         |
| Development builds and their acceptance fixtures cannot claim the real browser host            | `BrowserNativeStartupTests.studioDevelopmentNeverClaimsChromeNativeHost`                                                                   | Fixture recovery leaves host manifests untouched               |
| Development signing cannot authorize the production widget container                           | `DevelopmentEntitlementsTests.developmentCannotAuthorizeProductionContainer`                                                               | Company-team Debug build with declared entitlements            |
| Live fixture keyboard shielding requires staging and explicit opt-in; test hosts stay disarmed | `StagingKeyboardShieldTests.fixturePermissionBoundary`                                                                                     | Accessibility grant, blocked Quit, Force Quit and restored tap |

This file maps completed todo items (`[x]`) in `Documentation/todos.md` to automated behavior tests.

Signed-build/manual validation for shutdown, WidgetKit, the privileged helper,
Sparkle, notarization, and related Apple-provisioned release surfaces lives in
`Documentation/RELEASE.md`; this matrix intentionally tracks automated coverage
only. CloudKit and Calendar are dormant in v0.1. Model behavior fixtures use
`makeTestAppModel()` or `LockoutDeadlineStore.ephemeralForTesting()` so unit
tests cannot read or mutate a user's App Group lockout record.

## 0. Foundation and Project Structure

- `Adopt the Studio website and Mintlify standard` (in progress).
  - `landing/tests/unit/site-worker.test.mjs` covers docs/asset/search delegation,
    path/query/forwarded origin, cookie/Authorization/Cloudflare Access header
    isolation, redirects/errors and HTML-guide mode behavior.
  - `landing/tests/acceptance/site.spec.mjs` covers clean/HTML aliases, direct
    URL/reload, Back/Forward, keyboard/reduced motion, the unconfigured license
    error and 404 behavior. Its local server explicitly selects HTML-guide mode
    through the native `--var` option to retain deterministic fallback coverage.
  - `scripts/landing-contract.test.mjs` covers public account, download and legal
    content. Shared docs generation and pinned native Mintlify validation cover
    the generated configuration and documentation source.
  - Ordinary website CI uses the frozen registry lock, Astro build and existing
    three-browser checks. Manual staging selects exact successful main output,
    checks main before deployment and uses the separate staging credential.
  - Protected staging must separately accept the real Mintlify HTML, navigation,
    assets, anchors, search, discovery and `/docs/mcp` alias. Unit fixtures and
    fallback browser checks do not establish hosted proxy acceptance.
  - `scripts/user-docs.test.mjs` retains reader metadata and page-link checks,
    including the existing public MCP guide canonical URL.

- `Bundle the pinned Chrome native messaging host.`
  - `BrowserNativeProtocolTests` checks versioning, strict fields, correlation, and framing limits.
  - `BrowserNativeStoreTests` checks signed state, tampering, expiry, permissions, scrubbing, and pruning.
  - `BrowserNativeHostTests` checks offline snapshot reads, signed heartbeat state, bounded review waits, and bounded signed-policy revision waits.
  - `BrowserNativeInstallationTests` checks the public-key-derived development ID, origin validation, and manifest ownership.
  - `BrowserNativeLifecycleTests` checks app queue processing, restart exact-task resolution, fail-closed migration behavior, and uninstall cleanup.
  - `DocketBrowserPolicyClientTests/queuedReviewRejectsStaleResponse()` and `queuedReviewRejectsAnotherSession()` check rejection before applying a grant.
- `Isolate native host flavors and revoke live hosts before uninstall.`
  - `BrowserNativeInstallationTests/developmentAndProductionInstallAndUninstallIndependently()` and `installationRejectsUnsafeExecutable(kind:)` check manifest isolation and executable validation.
  - `BrowserNativeStoreTests/oversizedDestinationCannotPoisonAnExistingQueue()`, `oversizedSignedResponseLeavesPriorQueueUnchanged()`, `requestByteBoundaryAndMaximumQueueStayReadable(unicodeAnswers:)`, and `completeSignedRecordAcceptsItsLastFittingSize()` check request and record size boundaries.
  - `BrowserNativeHostTests/liveHostCannotRecreateStateAfterUninstall()` and `revokedMarkerBlocksEveryMutationWithoutCreatingFiles()` check marker revocation.
  - `BrowserNativeLifecycleTests/uninstallRevokesAWaitingHostAndPreservesOtherFlavor()` checks the app uninstall path with a waiting host. Browser lifecycle fixtures inject an isolated Keychain eraser so unsigned CI validates browser state rather than depending on the runner's Keychain entitlements.
- `Build the task-scoped Chrome MV3 extension.`
  - `destination.test.ts` checks removal of credentials, query strings, fragments, default ports, and unsupported schemes before review.
  - `rules.test.ts` checks one low-priority top-level block, higher-priority exact-origin and case-sensitive path-prefix allows, subresource exclusion, and current-clock grant and break expiry.
  - `controller.test.ts` checks first-activation block-first installation, one-update restoration, startup recovery after cached DNR restoration fails, revision long-poll revocation without an alarm, refresh, grant, and expiry when the base block persists, block-only fallback after unsupported or rejected regex validation, the 1,000-regex quota, 30-second heartbeat, task-switch response rejection without queue starvation, opaque blocker routing, first-activation foreign-blocker exclusion, grant-before-reopen ordering, one-challenge justification retention and clearing, the 1,000-character contract, the 8,192-byte UTF-8 limit, host failure, and private request expiry.
  - `policy-watch.test.ts` checks restart after native-host recovery and rejects duplicate long polls.
  - `blocker-state.test.ts` checks targeted-question restoration, original-justification preservation, one-field challenge submission, and character and byte limits without Chrome.
  - `manifest.test.ts` checks the MV3 permissions, minimum Chrome 120, HTTP and HTTPS host access, service-worker declaration, icons, homepage, a keyless first-upload draft, the public-key-derived development identity, valid RSA production keys, and rejection of malformed or reused development identities.
  - `build.test.ts` checks development, keyless draft, and production flavors, production identity failure, native-host isolation, packaged icon dimensions, and the extension-local blocker prompt.
  - `icon.test.ts` compiles the shipping Curfew app icon, checks export dimensions, transparency, and the 128-pixel safe margin, then compares decoded raster channels within 1% normalized RMS. The byte-equality regression failed on the macOS 27 SDK with unchanged source; measured raster differences stay below 0.75%. The tolerance covers SDK rasterization differences without replacing the committed artwork.
  - `package.test.ts` checks that the keyless draft can create the first Web Store item and that the production upload ZIP refuses a missing identity, contains only files from a fresh production build, and repeats byte for byte from the same inputs.
  - `DocketBrowserPolicyClientTests/acceptedDestinationReviewsAreAuditedWithoutPrivateInput()` checks the stable event name, one event for each accepted challenge, grant, and denial, and the three-field redacted detail.
  - `DocketBrowserPolicyClientTests/taskSwitchInvalidatesReviewResult(kind:)` checks that stale-session Athena results do not write browser audit records.

- `Convert app shell to a standard macOS app window (LSUIElement = false) with menu bar quick access.`
  - `AppConfigurationTests/hostAppIsWindowed()`
- `Default debug/Xcode launch starts with enforcement disarmed unless explicitly enabled.`
  - `LaunchBehaviorTests/debugLaunchDefaultsToSafeMode()`
  - `LaunchBehaviorTests/releaseLaunchStartsByDefault()`
- `Add a dedicated app launch coordinator so app startup orchestration is isolated from scene composition.`
  - `AppCoordinatorTests/startsEnforcement()`
  - `AppCoordinatorTests/doesNotStartWhenDisallowed()`
- `Add feature flags for deferred modules (widget/cloud/MCP/privileged helper) with safe defaults off.`
  - `FeatureFlagTests/defaultsAreOff()`
  - `FeatureFlagTests/shippingV1ExcludesPreviewIntegrations()`
- `Keep Release capabilities limited to the v0.1 entitlement contract.`
  - `scripts/verify-release-artifact.sh` compares signed entitlements exactly.

## 1. Schedule + Enforcement Core

- `Propose 22:00–06:00 on fresh installs without rewriting saved schedules.`
  - `NewInstallScheduleTests/freshInstallProposesTenToSix()`
  - `NewInstallScheduleTests/freshInstallOvernightBoundary(corruptSettings:)`
  - `NewInstallScheduleTests/existingSettingsRetainCustomSchedule()`
- `First-run schedule edits apply immediately but opening the editor does not arm it.`
  - `FirstRunSafetyFlowTests/scheduleNeedsExplicitChoice()`
  - `FirstRunSafetyFlowTests/remoteOnlyChoiceAdvancesWithoutSchedule()`
  - `FirstRunScheduleEditTests/firstRunScheduleEditIsImmediate()`
  - `FirstRunSafetyModelTests/remoteOnlyScheduleEditIsImmediate()`
  - `WeeklyScheduleReviewTests/allSevenRulesAreVisible()`
  - `FirstRunSafetyModelTests/immediateLockNeedsSeparateAcknowledgement()`
  - `FirstRunSafetyModelTests/enableNeedsSeparateImmediateLockAcknowledgement()`
  - `FirstRunSafetyModelTests/boundaryIsCheckedAtActivation()`
  - `CurfewUITests/testSetupScheduleChoiceIsExplicitAndGatesAccess()`
  - `MarketingCaptureTests/testCaptureAStateConsistencySetupReview()`
  - `MarketingCaptureTests/testCaptureAStateConsistencySetupPermission()`
  - `SetupReviewDemoTests` requires the demo model to open a reviewed setup on its summary or permission screen from construction, as the setup window reads it before the scenario applies. A first-run demo still opens on the welcome.
  - `MarketingCaptureTests/testCaptureWorkspaceMatrix()` makes the explicit schedule choice before advancing.
- `Curfew Dev migration requires local schedule consent while retaining remote deadlines.`
  - `AutomaticScheduleConsentPolicyTests/developmentInstallDefaultsToRemoteOnly()` covers the signed development bundle and an explicit opt-in.
  - `AutomaticScheduleConsentPolicyTests/developmentIdentityOverridesProductionEnvironment()` prevents inherited flavor variables from rearming the signed development app.
  - `CurfewFlavorTests/developmentAppOverridesEnvironment()` pins the app-target identity boundary.
  - `DevelopmentScheduleMigrationTests/completedDevelopmentDefaultsToRemoteOnly(flavor:)` covers the retained development store, durable persistence of the protective off value, and the UI distinction from an explicit choice; `FirstRunSafetyModelTests/completedProductionInstallKeepsSchedule()` keeps production's missing-consent behavior unchanged.
  - Active-schedule app-host fixtures in `DisplayClockTests`, `LifecycleWiringTests`, and `AuditWiringTests` save explicit weekly consent before constructing the model. `DeviceStatusWiringTests` and `DeviceStatusFailureIsolationTests` opt into their all-day-locked scenarios through `DeviceStatusWiringHarness`; `AccountLifecycleWiringTests` opts in only for schedule edits. Remote-only command/status cases select the development flavor and leave consent absent, preserving coverage of a disabled weekly schedule with lock-capable saved rules.
  - `DocketBrowserPolicyClientTests/oauthRegistrationIsPersistedAndReused()` selects production endpoints and production callback identity explicitly, independent of the app test host.
  - `DeviceStatusWiringTests/remoteOnlyStatusUsesInactiveSchedule()` checks the local day-off state, reported unknown phase, and inactive schedule digest with saved all-day-locked rules; an unarmed Mac must not claim live enforcement.
  - `AutomaticScheduleConsentPolicyTests/studioDevMigrationStaysOff()`
  - `ScheduleConsentReadSurfaceTests/intentDoesNotPredictAnInactiveLock()`
  - `CurfewMCPAccessTests/inactiveScheduleIsLabeled()`
  - `ScheduleConsentReadSurfaceTests/intentReportsObservedRemoteLock()`
  - `FirstRunSafetyModelTests/remoteOnlyPreservesDurableDeadline(kind:)`
  - `FirstRunSafetyModelTests/activeScheduleWeakeningStillQueues()`
  - `AccountLifecycleWiringTests/authenticatedRemoteResultPresentsLockout()`
- `After setup, weaker edits still obey the anti-bypass cooldown.`
  - `AuditWiringTests/weakerScheduleChangeIsRecorded()`
  - `SchedulePolicyEngineTests/weakeningChangeHas24HourCooldown()`

- `Implement weekly schedule model (per-day end time, unlock time, day-off support).`
  - `ScheduleResolutionTests/scheduleWindowResolvesSpringForwardGap()`
  - `CurfewEnforcementEngineTests/dayOffState()`
- `Implement schedule presets: 9-to-5, Startup Hours, Half Day.`
  - `SchedulePresetTests/presetDefaults()`
- `Enforce anti-bypass policy:`
  - `SchedulePolicyEngineTests/classifyLaterLockAsWeaker()`
  - `SchedulePolicyEngineTests/classifyEarlierLockAsStricter()`
- `Stricter schedule changes can apply next day.`
  - `SchedulePolicyEngineTests/stricterChangeAppliesNextDay()`
- `Weaker schedule changes require 24-hour cooldown.`
  - `SchedulePolicyEngineTests/weakeningChangeHas24HourCooldown()`
- `Setting the clock ahead does not shorten a schedule or limit wait.`
  - `WallClockJumpTests` (ordinary time and sleep, clock moved ahead or back, another boot, shifting every waiting change)
  - `WallClockCompensationTests` (clock set two days ahead, real time still applies, relaunch in the same boot)
- `Raised weekly limits wait like a looser schedule; lowered limits apply at once.`
  - `WeeklyLimitPolicyTests` (raise waits for each limit, same boundary as the schedule, lower applies, lower clears a waiting raise, replace, shrink keeps time, set back cancels, limits wait independently, setup applies at once, applies on time, held while locked, clock set back, stale entries dropped, synced raises wait and cannot be backdated, sync echo keeps time, synced lower applies, encoding round trip, legacy payload, store relaunch)
  - `WeeklyLimitWaitTests` (5:55 PM raise, lower, replace and cancel, every reader uses the value in force: Today's more time, MCP extension, the widget snapshot and the lock's override; relaunch, clock set back and forward into the lock, week rollover, schedule off, setup, CloudKit receipt, row wording)
  - `BudgetCommandTests/waitingRaiseIsNotReported()`
  - Snapshots: `DestinationSnapshotTests/testRenderWaitingLimitRaises` writes `curfew-settings-limits-{steady,waiting}-{light,dark}.png`.
- `Add DST-safe local timezone handling and schedule resolution tests.`
  - `ScheduleResolutionTests/scheduleWindowResolvesSpringForwardGap()`
- `Add schedule summary sentence generation for Settings.`
  - `ScheduleResolutionTests/scheduleSummarySentenceForTomorrow()`
- `Add a single EnforcementSnapshot read model for UI surfaces.`
  - `EnforcementSnapshotTests/warningSnapshot()`
  - `EnforcementSnapshotTests/dayOffSnapshot()`

## 2. Warning Escalation

- `Implement warning stage engine for T-30, T-15, T-5, T-2, T-1, T-0.`
  - `WarningStageTests/stageBoundaries()`
- `Deliver warnings via UNUserNotificationCenter with categories/actions.`
  - `WarningNotificationManagerTests/earlyWarningPayload()`
  - `WarningNotificationManagerTests/finalWarningPayload()`
  - `WarningNotificationManagerTests/categoryDefinitions()`
- `Add snooze (1 minute) action only for T-30 and T-15.`
  - `WarningBehaviorTests/snoozeActionAvailability()`
  - `WarningNotificationManagerTests/earlyWarningPayload()`
- `Build click-through dim overlay windows with stage-specific opacity.`
  - `OverlayWindowConfigurationTests/warningWindowConfiguration()`
  - `WarningStageTests/overlayOpacityLevels()`
- `Add always-on-top floating timer for last 5 minutes.`
  - `OverlayWindowConfigurationTests/timerWindowConfiguration()`
  - `WarningBehaviorTests/floatingTimerStageAvailability()`
- `Add advanced settings to customize warning intervals.`
  - `CurfewEnforcementEngineTests/customWarningIntervals()`
  - `CurfewEnforcementEngineTests/extensionAvailabilityForCustomIntervals()`
  - `WarningIntervalsPersistenceTests/warningIntervalsPersistNormalized()`
- `Show actionable early warnings and persistent late cues over fullscreen apps.`
  - `OverlayWindowConfigurationTests/earlyNoticeWindowConfiguration()`
  - `OverlayWindowConfigurationTests/warningWindowConfiguration()`
  - `OverlayWindowConfigurationTests/timerWindowConfiguration()`
  - `WarningNoticeVisibilityTests/dismissalAppliesOnlyToTheCurrentStage()`
  - `LockScreenTests/noticeCountdown()` and `LockScreenTests/noticeCountdownLabel()` cover whole minutes until the final minute, then seconds, and the "left" label.
  - `OverlayWindowConfigurationTests/warningDimIsAVignette()` and `OverlayWindowConfigurationTests/noticeWindowIsStill()` cover the edge-weighted dim and the non-animating notice window.
  - `CurfewUITests/testEarlyWarningCanBeDismissedWithoutStoppingWork()`
  - `CurfewUITests/testWarningAndLockoutPresentation()`
  - `MarketingCaptureTests/testCaptureOverlays()` captures early notices, the late timer, and the lockout during and after its fade in both appearances. Its attachment check accepts Retina scale while rejecting cropped captures.
  - `PresentationStateTests/uncroppedCapture()` keeps the screenshot scale check in the capture harness.
  - `WarningNotificationManagerTests/finalWarningPayload()` checks that T-0 has no separate banner.
- `Make the warning notice something the person can act on.`
  - `WarningNoticeInteractionTests/expiredNoticeIsNotLive()` and `noticeLeavesBeforeZero()` keep a run-out countdown off screen and finish the leave animation at zero.
  - `WarningNoticeInteractionTests/noticeCountsToTheRealDeadline()` counts to an override's re-lock instead of the passed schedule lock.
  - `WarningNoticeInteractionTests/earlyNoticesAutoDismiss()` covers the 20-second early notice and the staying late notices.
  - `WarningNoticeInteractionTests/earlyNoticeOffersBoth()`, `closingNoticeOffersCallItADay()`, `finalMinuteOffersNothing()` and `nothingOfferedMeansNoRow()` cover the actions per stage.
  - `WarningNoticeInteractionTests/closeButtonIsConcentric()` and `closeButtonDrawsAtItsDiameter()` keep the system glass close button concentric with the panel's corner at its real drawn size.
  - `WarningNoticeInteractionTests/actionButtonsStandOffThePanel()` keeps the buttons visible under Reduce Transparency.
  - `WarningNoticeInteractionTests/noticeWindowIsInteractive()` covers first click and key focus without activation.
  - `LockSnapshotTests/testRenderWarningNotices()` and `testRenderWarningNoticeHover()` render the 30, 15, 5, 2 and 1 minute notices and the hover state.
- `Let the curfew warning darken gradually.`
  - `LockScreenTests/duskIsContinuous()` keeps every one-second step of the dusk below 1% over the last five minutes.
  - `LockScreenTests/noticeDeepensIntoNight()` starts the panel at the palette's dusk plum, ends it at the lock's night, and keeps every step darker than the one before.
  - `VoicePackTests/stageLines()`, `TodayBehaviorTests/warningLines()`, `LockScreenTests/warningPayloads()` and `LiteralCopyTests` pin the plain Firm warning lines.
  - `OverlayWindowConfigurationTests/warningDimIsAVignette()` keeps the dim heavier at the edges than at the center.
  - `WarningNoticeInteractionTests/closeButtonDrawsAtItsDiameter()` covers the system glass close button's size.
- `Keep the curfew warning on screen while switching Spaces.`
  - `SpaceWindowsTests/makesAWindowForTheActiveSpace()`, `reusesTheSpacesWindow()`, `eachSpaceKeepsItsWindow()` and `removesDisconnectedDisplays()` cover one window per display per Space.
  - `OverlayWindowConfigurationTests/warningWindowConfiguration()`, `earlyNoticeWindowConfiguration()` and `noticeWindowIsStill()` keep the dim and notice windows off "every Space", which macOS hides during a Space slide.
  - The slide itself has no automated test: it needs a real Space switch. It was checked by screen recordings of a Space switch with the demo warning up.
- `Keep the lock screen covering the screen while switching Spaces.`
  - `OverlayContinuityTests/addsAWindowOnANewSpace()`, `reusesTheSpacesWindow()`, `leavesEverySpace()` and `removesEverySpaceOfADisconnectedDisplay()` cover one lock window per display per Space, a return to a Space keeping that Space's window and SwiftUI host, the release fading every Space's window, and an unplugged display giving up all of them.
  - `OverlayWindowConfigurationTests/lockoutWindowConfiguration()` and `daybreakWindowConfiguration()` keep the lock and morning windows off "every Space", which macOS hides during a Space slide.
  - The slide itself has no automated test: it needs a real Space switch. It was checked by screen recordings of Control-arrow Space switches with the demo lock up, before and after the change.
- `Stop the lock screen from being swiped away to another Space.`
  - `LockoutShortcutPolicyTests/blocksDockGestures()` swallows event types 29, 30 and 31 and passes scrolling, clicks and keys.
  - `LockoutShortcutPolicyTests/tapListensForDockGestures()` keeps those gesture types in the tap's event mask next to keys.
  - `LockoutShortcutPolicyTests/blocksDesktopNumberShortcuts()` blocks Control-1 through Control-0.
  - The physical swipe has no automated test: it needs a trackpad. It is checked by running the same tap on a Mac and swiping.

## 3. Lockout Experience

- `Build full-screen lockout windows on all displays and spaces.`
  - `OverlayWindowConfigurationTests/lockoutWindowConfiguration()`
- `Add .screenSaver-level window behavior and input capture.`
  - `OverlayWindowConfigurationTests/lockoutWindowConfiguration()`
- `Add keyboard shortcut interception strategy for lockout.`
  - `LockoutShortcutPolicyTests/blocksTargetedShortcuts()`
  - `LockoutShortcutPolicyTests/allowsUnrelatedShortcuts()`
- `Show the lockout before blocking shortcuts and fade content without exposing the desktop.`
  - `OverlayWindowConfigurationTests/lockoutWindowConfiguration()`
  - `LockoutArrivalAnimationTests/motionPolicy()`
  - `PresentationStateTests/liveLockoutMessage()` keeps the lockout text bound to the model while the arrival view stays mounted.
  - `CurfewUITests/testWarningAndLockoutPresentation()`
- `Implement rotating encouragement messages.`
  - `EncouragementMessageRotationTests/messageRotationWraps()`
- `Implement lockout visual design (time, unlock time, optional stats card).`
  - `MenuBarPresentationModelTests/symbolAndStatusForPhase()`
  - `MenuBarPresentationModelTests/timeRemainingTextFormatting()`
- `Respect accessibility settings: VoiceOver, reduce motion, reduce transparency.`
  - `AccessibilityConfigurationTests/reduceMotionConfiguration()`
  - `AccessibilityConfigurationTests/reduceTransparencyConfiguration()`
  - `AccessibilityConfigurationTests/voiceOverSummaryIncludesUnlockCopy()`
  - `CurfewUITests/testWarningAndLockoutPresentation()`
  - `CurfewUITests/testOverrideRequiresCooldownReasonAndHold()`

## 4. Shutdown Manager

- `Implement optional auto-shutdown delay setting (1-60 min, default 10).`
  - `AutoShutdownConfigurationTests/defaultAutoShutdownDelay()`
  - `AutoShutdownConfigurationTests/shutdownDelayMinimumClamp()`
- `Show lockout countdown UI for shutdown.`
  - `AutoShutdownConfigurationTests/shutdownCountdownStatusLine()`
- `Request graceful app termination before shutdown.`
  - `ShutdownWorkflowTests/gracefulBeforeShutdown()`
- `Implement shutdown retry once after 60 seconds on failure.`
  - `ShutdownWorkflowTests/retriesOnceAfterFailure()`
- `Keep lockout active if shutdown ultimately fails.`
  - `ShutdownWorkflowTests/failureAfterRetryKeepsLockoutState()`
- `Graceful termination skips the protected-work allowlist.`
  - `ProtectedWorkPolicyTests/defaultsProtectAgentHosts()`
  - `ProtectedWorkPolicyTests/unlistedApplicationsAreTerminated()`
  - `ProtectedWorkPolicyTests/matchingIsExactAndCaseInsensitive()`
  - `ProtectedWorkShutdownTests/policyReachesTheController()`
- `Shutdown defers while protected work is live, bounded.`
  - `ProtectedWorkShutdownTests/activeWorkDefersTheShutdown()`
  - `ProtectedWorkShutdownTests/deferralIsBounded()`
  - `ProtectedWorkShutdownTests/finishingWorkResumesTheShutdown()`
  - `ProtectedWorkShutdownTests/leavingLockoutResetsTheDeferral()`
  - `ProtectedWorkDeferralTests/deferralIsBounded()`
  - `ProtectedWorkDeferralTests/renewalCannotReopenTheWindow()`
  - `ProtectedWorkDeferralTests/restartResumesTheWindow()`
- `Background agents survive lockout without having to declare themselves.`
  - `LiveProtectedWorkTests/liveAgentProcessCounts()`
  - `LiveProtectedWorkTests/unlistedProcessIsNotProtected()`
  - `LiveProtectedWorkTests/matchingIsExactAndCaseInsensitive()`
  - `LiveProtectedWorkTests/sparedProcessesDoNotAutomaticallyDefer()`
  - `LiveProtectedWorkTests/emptyListDisablesLivenessDeferral()`
  - `LiveProtectedWorkTests/sysctlReaderSeesASpawnedProcess()`
  - `LiveProtectedWorkTests/terminatedProcessStopsCounting()`
  - `ProtectedWorkLivenessTests/realAgentProcessDefersAutoShutdown()`
  - `ProtectedWorkLivenessTests/realAgentProcessDefersDaemonShutdown()`
  - `ProtectedWorkLivenessTests/bothPathsHoldThenResume()`
  - `ProtectedWorkLivenessTests/livenessHoldIsBounded()`
  - `ProtectedWorkShutdownTests/observedWorkDefersTheShutdown()`
  - `DaemonEnforcementDecisionTests/observedWorkHoldsTheDaemon()`
- `A session held over the network survives lockout.`
  - `LiveProtectedWorkTests/remoteSessionCounts()`
  - `LiveProtectedWorkTests/consoleSessionDoesNotCount()`
  - `LiveProtectedWorkTests/remoteSessionsCanBeDisabled()`
  - `LiveProtectedWorkTests/utmpxReaderReturnsWellFormedSessions()`
  - `ProtectedWorkLivenessTests/sshSessionDefersAutoShutdown()`
  - `ProtectedWorkLivenessTests/sshSessionDefersDaemonShutdown()`
  - `ProtectedWorkLivenessTests/consoleSessionDefersNothing()`
- `The carve-out never becomes a general escape hatch.`
  - `ProtectedWorkLivenessTests/nonAllowlistedProcessIsStillTerminated()`
  - `DaemonEnforcementDecisionTests/observingNothingStillShutsDown()`
  - `ProtectedWorkPolicyTests/alwaysOnHostsDoNotDefer()`
  - `ProtectedWorkPolicyTests/decodingTolerateAMissingLivenessConfiguration()`
- `The daemon's persisted deferral window closes when the app heartbeat recovers.`
  - `DaemonEnforcementDecisionTests/recoveryClosesTheWindowWithinOneLockout()`
  - `DaemonEnforcementDecisionTests/freshHeartbeatWaits()`
  - `DaemonEnforcementDecisionTests/staleMarkerFromAPreviousWindowIsIgnored()`
  - `DaemonEnforcementDecisionTests/futureDatedMarkerIsIgnored()`
  - `DaemonEnforcementDecisionTests/continuousIncidentIsBounded()`
  - `DaemonEnforcementDecisionTests/restartResumesTheSameWindow()`
  - `DaemonEnforcementDecisionTests/noProtectedWorkShutsDown()`
  - `DaemonEnforcementDecisionTests/shutdownIsNotReissued()`
  - `DaemonEnforcementDecisionTests/breakGlassStandsDownAndClearsTheMarker()`
  - `DaemonEnforcementDecisionTests/exitPathsClearTheMarker()`
- `The deferral bound cannot be configured or hand-edited away.`
  - `ProtectedWorkPolicyTests/deferralIsClampedOnConstruction()`
  - `ProtectedWorkPolicyTests/decodingClampsDeferral()`
- `Only surface auto-shutdown when the current build carries the Apple Events automation entitlement.`
  - `ShutdownSupportTests/shutdownAvailabilityMatchesEntitlements()`
  - `ShutdownPanelStateTests/unavailableStateCarriesReleaseGuidance()`
  - `ShutdownPanelStateTests/availableStateExplainsAutomationPrompt()`
- `If the user denies Automation permission for System Events shutdown, stop retrying and show a recovery path to Automation settings.`
  - `ShutdownWorkflowTests/permissionDeniedStopsRetrying()`
  - `AutoShutdownConfigurationTests/shutdownPermissionDeniedStatusLine()`

## 5. Bypass Protection + Privileged Layer

- `Release enforcement ownership only for the seeded PID and bundle identity.`
  - `EnforcementOwnershipTests/releaseRespectsOwnership()`
  - `EnforcementOwnershipTests/releaseRejectsWrongBundleIdentifier()`
- `Migrate legacy deadline records to UUID-bearing records.`
  - `PrivilegedDaemonProtocolTests/legacyDeadlineMigration()`
  - `PrivilegedDaemonProtocolTests/legacyDeadlineStorePersistsMigration()`
- `Persist daemon-owned state atomically with root-safe permissions.`
  - `PrivilegedDaemonProtocolTests/daemonStateStorageContract()`
- `Arm, heartbeat, complete, and recover lockouts deterministically.`
  - `PrivilegedDaemonProtocolTests/armRejectsExpiredDeadline()`
  - `PrivilegedDaemonProtocolTests/heartbeatKeepsLockoutAlive()`
  - `PrivilegedDaemonWiringTests/activeLockoutHeartbeatIsThrottled()`
  - `PrivilegedDaemonProtocolTests/naturalCompletionCannotBypassDeadline()`
  - `PrivilegedDaemonProtocolTests/approvedOverrideCompletesLockout()`
  - `PrivilegedDaemonProtocolTests/restartRecovery()`
- `Issue stale-heartbeat shutdown once and reject uninstall while active.`
  - `PrivilegedDaemonProtocolTests/staleHeartbeatRequestsOneShutdown()`
  - `PrivilegedDaemonProtocolTests/uninstallRejectedDuringLockout()`
- `Authenticate every XPC message by audit-token signing identity, accepting only the exact Team ID and app bundle ID.`
  - `PrivilegedDaemonProtocolTests/clientIdentityPolicy()`
  - `PrivilegedDaemonProtocolTests/daemonSigningRequirement()`
- `Encode XPC requests and time out unresponsive channels.`
  - `PrivilegedDaemonProtocolTests/protocolPayloadRoundTrip()`
  - `PrivilegedDaemonProtocolTests/daemonRPCDeadlineTimesOut()`
  - `PrivilegedDaemonProtocolTests/daemonRPCDeadlineReturnsResponse()`
- `Package the embedded LaunchDaemon plist using SMAppService's BundleProgram layout.`
  - `DaemonPlistTests/plistUsesEmbeddedBundleProgram()`
- `Break-glass emergency release stands root-level enforcement down without the display.`
  - `BreakGlassStoreTests/issuedReleaseIsActive()`
  - `BreakGlassStoreTests/shortReasonIsRefused()`
  - `BreakGlassStoreTests/tamperedRecordIsRejected()`
  - `BreakGlassStoreTests/unsignedRecordIsIgnored()`
  - `BreakGlassStoreTests/releaseIsScopedToItsWindow()`
  - `BreakGlassStoreTests/releaseAgesOut()`
  - `BreakGlassStoreTests/futureDatedRecordIsIgnored()`
  - `BreakGlassStoreTests/clearRemovesTheRelease()`
  - `BreakGlassStoreTests/signedTimestampsSurvivePersistence(fraction:)`
  - `ProtectedWorkShutdownTests/breakGlassReleasesTheWorkflow()`
  - `ProtectedWorkShutdownTests/breakGlassOutranksDeferral()`
- `Revoking a break-glass release re-arms both the app and the daemon.`
  - `ProtectedWorkShutdownTests/breakGlassRevokeReArmsTheWorkflow()`
  - `ProtectedWorkShutdownTests/revokeRestoresTheFullDeferralBudget()`
  - `DaemonEnforcementDecisionTests/revokeReArmsTheDaemon()`
  - `DaemonEnforcementDecisionTests/revokeRestoresTheFullDeferralBudget()`
- `A shutdown already in flight is cancelled when protected work arrives.`
  - `DaemonEnforcementRuntimeTests/holdCancelsAShutdownAlreadyInFlight()`
  - `DaemonEnforcementRuntimeTests/cancellationDoesNotDisarmEnforcement()`
  - `DaemonEnforcementRuntimeTests/standDownCancels()`
  - `DaemonEnforcementRuntimeTests/exitCancels()`
  - `DaemonEnforcementRuntimeTests/recoveryDoesNotCancel()`
  - `DaemonEnforcementRuntimeTests/markerIsAlwaysWritten()`
  - `DaemonEnforcementRuntimeTests/standDownLogsOnTheTransition()`
  - `DaemonEnforcementRuntimeTests/exitClearsTheShadow()`
  - `DaemonEnforcementRuntimeTests/shutdownIsNotReissued()`
- `The app model actually feeds the shutdown workflow the carve-out's inputs.`
  - `ProtectedWorkWiringTests/policyReachesTheContext()`
  - `ProtectedWorkWiringTests/liveClaimReachesTheContext()`
  - `ProtectedWorkWiringTests/breakGlassReachesTheContext()`
  - `ProtectedWorkWiringTests/staleReleaseIsScopedOut()`
  - `ProtectedWorkWiringTests/naturalUnlockClearsCarveOutState()`
- `The app and the privileged daemon reach the same verdict on every tick.`
  - `EnforcementParityTests/revokeParity()`
  - `EnforcementParityTests/revokeWithLiveWorkParity()`
  - `EnforcementParityTests/releaseAfterDeferralParity()`
  - `EnforcementParityTests/boundedDeferralParity()`
  - `EnforcementParityTests/unblockedParity()`
- `The privileged daemon resolves the console user's home rather than /var/root.`
  - `SharedPathsTests/nonRootIsUnchanged()`
  - `SharedPathsTests/rootRedirectsToTheConsoleUser()`
  - `SharedPathsTests/rootWithoutConsoleUserFallsBack()`
  - `SharedPathsTests/newPathsLiveWithTheOtherSharedState()`
- `Protected-work claims are leases that expire on their own.`
  - `ProtectedWorkStoreTests/claimMakesWorkActive()`
  - `ProtectedWorkStoreTests/claimExpires()`
  - `ProtectedWorkStoreTests/renewalExtendsWithoutDuplicating()`
  - `ProtectedWorkStoreTests/leaseIsClamped()`
  - `ProtectedWorkStoreTests/releaseDropsTheClaim()`
  - `ProtectedWorkStoreTests/expiredClaimsArePruned()`
  - `ProtectedWorkStoreTests/unreadableFileFailsClosed()`
- `Mirror SMAppService daemon/login-item status into the Settings helper panel through testable service wrappers.`
  - `PrivilegedHelperManagerTests/refreshStatusMirrorsServices()`
  - `PrivilegedHelperManagerTests/installDaemonRegisters()`
  - `PrivilegedHelperManagerTests/installDaemonStoresError()`
  - `PrivilegedHelperManagerTests/loginItemRegistrationFlows()`
  - `PrivilegedHelperStatusCopyTests/helperStatusDescriptions()`
- `Expose the shipping MCP and privileged-helper controls in the isolated staging build so signed-device acceptance can install the daemon.`
  - `FeatureFlagTests/resolveWithStagingFeatures()`
  - `FeatureFlagTests/resolvedMatchesBuild()`
  - `scripts/release-entitlements.test.mjs` (`a staging build compiles the app and every embedded tool for the same service boundary`; checks Debug and StudioDev staging flags and excludes Release)

## 6. Extension and Override Systems

- `Implement weekly extension budget (default 3/week) and duration (default 15 min).`
  - `ExtensionBudgetTrackerTests/extensionBudgetDecrements()`
  - `OverrideRequestPolicyTests/overrideDefaults()`
- `Restrict extension requests to warning phase only.`
  - `CurfewEnforcementEngineTests/workingStateBeforeWarning()`
  - `CurfewEnforcementEngineTests/warningAtThirty()`
  - `CurfewEnforcementEngineTests/lockoutAtCurfew()`
- `Implement deliberate extension activation interaction (hold-to-confirm).`
  - `ExtensionActivationInteractionTests/tapDoesNotConsumeBudget()`
  - `ExtensionActivationInteractionTests/holdConfirmConsumesBudget()`
- `Implement extension reset day configuration (default Monday at unlock).`
  - `ExtensionResetConfigurationTests/defaultResetWeekdayIsMonday()`
  - `ExtensionResetConfigurationTests/extensionBudgetResetsOnBoundary()`
- `Enforce override limit (default 2/week) shared with lockout UI flow.`
  - `OverrideRequestPolicyTests/overrideDefaults()`

## 7. “Convince Me” Unlock Flow

- `Add subtle lockout entry point: Need to get back in?`
  - `OverrideRequestPolicyTests/overridePolicyValidation()`
- `Enforce 5-minute cooldown before unlock request form.`
  - `OverrideRequestPolicyTests/overridePolicyValidation()`
- `Require minimum 50-character justification.`
  - `OverrideRequestPolicyTests/overridePolicyValidation()`
- `Add consequence confirmation with 3-second hold-to-confirm.`
  - `OverrideRequestPolicyTests/overridePolicyValidation()`
- `Grant time-limited unlock (default 30 min), then re-lock automatically.`
  - `OverrideRequestPolicyTests/overrideDefaults()`
  - `OverrideWindowBehaviorTests/relocksAfterOverrideEnds()`
- `Log timestamp/device/reason/granted duration for each override event.`
  - `OverrideEventStoreTests/overrideEventsPersist()`
  - `OverrideEventLoggingTests/confirmOverrideLogsEvent()`

## 8. Menu Bar UI + Core Screens

- `Build menu bar icon state system (green/amber/red/gray/lock).`
  - `MenuBarPresentationModelTests/symbolAndStatusForPhase()`
- `Implement popover content: countdown, schedule, extension action, quick links.`
  - `MenuBarPresentationModelTests/symbolAndStatusForPhase()`
  - `MenuBarPresentationModelTests/timeRemainingTextFormatting()`
- `Build primary app window UX with overview, configuration, and getting started sections.`
  - `MainWorkspaceSectionTests/sectionSet()`
- `Build Settings app sections: schedule, enforcement, integrations, devices, advanced.`
  - `SettingsSectionTests/sectionSet()`

## 11.5 Audit log

- `JSON Lines records with schema version, ISO-8601 timestamp with offset, per-stream sequence, writing stream, actor, event type, and before→after state.`
  - `AuditLineEncoderTests/singleLine()`
  - `AuditLineEncoderTests/envelopeFields()`
  - `AuditLineEncoderTests/timestampKeepsOffset()`
  - `AuditLineEncoderTests/omitsEmptyFields()`
  - `AuditLineEncoderTests/detailIsDeterministic()`
  - `AuditLineEncoderTests/escapesControlCharacters()`
  - `AuditLineEncoderTests/actorTokenIsSanitised()`
  - `AuditLogWriterTests/sequenceIsMonotonic()`
  - `AuditLogWriterTests/appendIsAppendOnly()`
- `Separate file per writer so the app and the root daemon never interleave.`
  - `AuditLogRotationTests/streamsAreSeparateFiles()`
  - `AuditLogRotationTests/concurrentStreamsDoNotInterleave()`
  - `AuditLogWriterTests/writerOwnsStreamField()`
  - `AuditLogRotationTests/appStreamIsUserOnly()`
- `SHA-256 hash chain per stream, spanning rotations, recovered from the file on restart.`
  - `AuditLineEncoderTests/lineVerifies()`
  - `AuditLineEncoderTests/tamperingBreaksVerification()`
  - `AuditLineEncoderTests/truncatedLineFailsVerification()`
  - `AuditLineEncoderTests/chainLinks()`
  - `AuditLineEncoderTests/chainCoversPrev()`
  - `AuditLogWriterTests/chainIsIntactAcrossAppends()`
  - `AuditLogWriterTests/chainSurvivesProcessRestart()`
  - `AuditLogRotationTests/chainSpansRotation()`
  - `AuditLogWriterTests/streamOpenedReportsChainRecovery()`
- `Size + age rotation with a 25 MiB per-stream ceiling and 90-day retention on rotated segments.`
  - `AuditLogRotationTests/rotatesAtSizeCap()`
  - `AuditLogRotationTests/rotationEnforcesSegmentCap()`
  - `AuditLogRotationTests/rotationIsRecorded()`
  - `AuditLogRotationTests/retentionPrunesOldSegments()`
- `Redaction: reflection prose and override justifications are never written; MCP arguments are digested.`
  - `AuditRedactionTests/redactionKeepsNoProse()`
  - `AuditRedactionTests/digestIsStable()`
  - `AuditRedactionTests/digestDiscriminates()`
  - `AuditRedactionTests/encodedOverrideLineIsClean()`
  - `AuditRedactionTests/mcpArgumentsAreRedacted()`
  - `AuditOverrideRedactionTests/overrideGrantRedactsProse()`
- `Wired to enforcement, schedule, grant, MCP consent, and lifecycle paths.`
  - `AuditGrantWiringTests/phaseTransitionRecordsLockoutStart()`
  - `AuditGrantWiringTests/lockoutEndAttributesOverride()`
  - `AuditGrantWiringTests/steadyTicksAreSilent()`
  - `AuditGrantWiringTests/accessibilityLossIsRecorded()`
  - `AuditWiringTests/weakerScheduleChangeIsRecorded()`
  - `AuditWiringTests/mcpScheduleChangeIsAttributed()`
  - `AuditWiringTests/appliedScheduleChangeIsRecorded()`
  - `AuditWiringTests/deferralIsRecordedOnce()`
  - `AuditGrantWiringTests/extensionGrantIsRecorded()`
  - `AuditGrantWiringTests/extensionDenialIsRecorded()`
  - `AuditGrantWiringTests/overrideOutsideLockoutIsDenied()`
  - `AuditGrantWiringTests/mcpDenialIsRecorded()`
  - `AuditGrantWiringTests/mcpQueuedIsRecorded()`
  - `AuditGrantWiringTests/disabledLogDropsRecords()`
- `MCP consent verdicts name who actually decided, and an auto-approval writes one record.`
  - `AuditGrantWiringTests/overrideGuardDenialIsAttributedToApp()`
  - `AuditGrantWiringTests/policyDenialIsAttributedToApp()`
  - `AuditGrantWiringTests/consentSheetDenialIsAttributedToUser()`
  - `AuditGrantWiringTests/consentSheetApprovalIsAttributedToUser()`
  - `AuditGrantWiringTests/autoApprovalWritesOneAppRecord()`
- `Daemon observations are recorded in both directions, including a break-glass release lifting.`
  - `DaemonAuditObserverTests/breakGlassArrivalIsRecorded()`
  - `DaemonAuditObserverTests/breakGlassEndingIsRecorded()`
  - `DaemonAuditObserverTests/breakGlassKeyResetsAfterClearing()`
  - `DaemonAuditObserverTests/breakGlassIsNotRepeated()`
  - `DaemonAuditObserverTests/protectedWorkIsRecordedBothWays()`
  - `DaemonAuditObserverTests/heartbeatIsRecordedBothWays()`
  - `DaemonAuditObserverTests/missingHeartbeatRecordsSentinelAge()`
  - `DaemonAuditObserverTests/shadowSourcedDeadlineIsRecorded()`
  - `DaemonAuditObserverTests/deadlineIsNotRepeated()`
- `A shutdown that fails to launch is never recorded as issued.`
  - `DaemonAuditWiringTests/failedShutdownLaunchIsRecordedAsFailure()`
- `Rotation writes its marker as the first line of the new segment, chained to the old one.`
  - `AuditLogRotationTests/rotationIsRecorded()`
  - `AuditLogRotationTests/chainSpansRotation()`
- `Daemon actions are recorded where the decision becomes a machine action.`
  - `DaemonAuditWiringTests/shutdownIssueIsRecorded()`
  - `DaemonAuditWiringTests/protectedWorkCancellationIsRecorded()`
  - `DaemonAuditWiringTests/breakGlassCancellationIsRecorded()`
  - `DaemonAuditWiringTests/lockoutEndCancellationIsRecorded()`
  - `DaemonAuditWiringTests/recoveredHeartbeatRecordsNoCancellation()`
  - `DaemonAuditWiringTests/standDownIsRecordedOnce()`
  - `DaemonAuditWiringTests/holdIsRecordedOncePerWindow()`
  - `DaemonAuditWiringTests/deferralWindowOpenAndCloseAreRecorded()`
  - `DaemonAuditWiringTests/noSpuriousDeferralCloseOnStart()`
- `The respawn deterrent's arm, disarm, and arm-failure outcomes are recorded.`
  - `AuditRespawnGuardTests/respawnGuardArmIsRecorded()`
  - `AuditRespawnGuardTests/respawnGuardDisarmIsRecorded()`
  - `AuditRespawnGuardTests/respawnGuardArmFailureIsRecorded()`

## 12. WidgetKit

- `Mirror widget settings + activity data into shared storage before wiring the WidgetKit target.`
  - `WidgetSharedStateStoreTests/settingsSnapshotRoundTrips()`
  - `WidgetSharedStateStoreTests/migratesLegacyActivityDatabase()`
- `Wire the Xcode Widget Extension target into the app bundle.`
  - Build verification: `xcodebuild -list -project Curfew.xcodeproj`
  - Build verification: `xcodebuild build -project Curfew.xcodeproj -scheme CurfewWidget -destination 'platform=macOS'`
- `Use the widget extension kind identifier when reloading host-app timelines.`
  - `WidgetIdentityTests/kindMatchesWidgetExtension()`

## 15. Onboarding

- `Setup opens on every launch until it is completed, at the step the person reached, and opens alone.`
  - `SetupReturnTests/reopensUntilCompleted()`, `resumesAtStep()` and
    `finishedSetupReopensAsSummary()`.
  - `SetupReturnTests/mainWindowWaitsForSetup()` keeps the main window closed
    while setup is pending; `finishOpensToday()` opens it when setup ends.
  - `SetupReturnTests/windowSizeMatchesContent()` keeps the window's default
    size equal to what its content needs.
  - `CurfewTests/enforcementArmsOnlyAfterSetupCompletion()` uses an ephemeral
    deadline store so the unit suite never reads a real App Group lockout record.
- `Build first-run setup as a welcome and one thing per screen over the Horizon sky.`
  - `GettingStartedFlowTests/stepsInOrder()`, `headings()`, `welcomeBegins()`,
    `choosingScheduleAdvances()`, `grantWhileWaitingContinues()`,
    `commitMovesToOptional()`, `commitSkipsOptionalWhenNothingIsOffered()`,
    `backFromPermissions()`, `progressRoundTrip()`, `resumingOnTheQuestion()`,
    `resumingCannotSkipCommit()` and `returningUser()` cover the order of the
    screens, the gate and where setup reopens.
  - `SetupOptionalAskTests` covers which optional asks are offered and in what
    order; `SetupScheduleStepTests` covers the quarter hour steps, the wrap
    past midnight and the bounds on the day's length.
  - `GettingStartedCopyTests/welcome()`, `permissionLine()`, `defaultsLine()`,
    `readyLineTonight()`, `readyLineOtherDays()` and `wordsTable()` cover the
    words on each screen.
  - `SetupSkyStoryTests` covers the hour each screen rests on, that the sky
    only runs forward, the sweep between screens and the welcome's day.
  - `SetupSkyContrastTests/restingScreensAreReadable(scene:)` samples the sky
    behind every place setup puts text, on each resting screen and at two
    window sizes, and requires 4.5 to 1; `middayFails()` proves the check can
    fail and `primaryButton()` covers the button's own fill.
  - `SetupScheduleTests/prefill()`, `applyDraft()` and `nextCurfew()` cover
    the question's prefill, the single schedule write and tonight's curfew.
  - `DestinationSnapshotTests/testRenderSetupSteps()` writes every screen plus
    the drag panel and lock preview for `just snapshot`.
  - `CurfewUITests/testOnboardingStartsAtARealGate()`,
    `testSetupScheduleChoiceIsExplicitAndGatesAccess()` and
    `testFirstRunSetupOpensWithoutMainWindow()` need a graphical lane. Not
    covered by any test: the welcome's motion and the sweeps, which are
    watched in a recording.
- `Setup completion requires an explicit schedule choice (or no schedule yet) and real Accessibility trust.`
  - `FirstRunSafetyFlowTests/scheduleNeedsExplicitChoice()`,
    `weeklyChoiceAdvances()` and `remoteOnlyChoiceAdvancesWithoutSchedule()`.
  - `GettingStartedFlowTests/permissionsGate()`, `grantWhileWaitingContinues()`
    and `existingGrantDoesNotAutoContinue()`.
  - `FirstRunSafetyModelTests/immediateLockNeedsSeparateAcknowledgement()`
    keeps the "this Mac locks right away" confirmation.
- `Step 2 drag helper: open the Accessibility pane without the system prompt, float the app icon beside System Settings, follow the window, fall back to a screen corner, and advance on grant.`
  - `AccessibilityDragHelperTests` (all) with injected window frames, trust
    and panel presenter; `SetupPromptTimingTests/paneOpensWithoutPrompt()`.
  - The real drag into System Settings needs a signed build on a real Mac.
- `Notifications and the Curfew helper are requested only on step 2.`
  - `SetupPromptTimingTests/startDoesNotRequestNotifications()`.
- `The lock preview cannot arm, record or set a deadline, and always ends.`
  - `LockPreviewSafetyTests/previewIsInert()` and `previewEndsOnRequest()`.
- `No health warning before setup completes; an absent Curfew helper is healthy; a broken one is still reported.`
  - `SetupHealthTests` (all).
- `Allow onboarding relaunch from Settings.`
  - `SetupUXTests/gettingStartedActionRoutesThroughScene()`
- `Setup navigation works before the main workspace has opened.`
  - `AppSettingsRoutingTests/earlySetupRequestWaitsForScene()` retains and
    coalesces requests until a scene supplies its actions.
  - `AppSettingsRoutingTests/setupDismissalDoesNotNeedMainWindow()` and
    `earlyDismissalSupersedesPendingOpen()` verify dismissal without the main
    window and prevent deferred setup from reopening after cancellation.
  - `AppSettingsRoutingTests/setupModelActionsRouteWithoutMainWindow()` and
    `earlyWorkspaceNavigationRetainsScheduleIntent()` cover the model routing
    boundary and the pending Schedule destination.
  - `CurfewUITests/testSetupReviewOpensAndDismissesWithoutMainWindow()`,
    `testMenuOpenedSetupDismissesWithoutMainWindow()`, and
    `testFirstRunSetupOpensWithoutMainWindow()` exercise the unsigned fixture with
    main-window launch suppressed. These require a working graphical test lane;
    router tests alone do not establish installed-app acceptance.
- `Schedule editor and summary copy should make the editable times read as work-window boundaries, not ambiguous lock/unlock jargon.`
  - `ScheduleSurfaceCopyTests/scheduleLabelsExplainWorkWindow()`
  - `SchedulePolicyEngineTests/scheduleSummarySentenceForTomorrow()`

## 16. Reflection and AI Access

- `Present user-confirmed morning and evening reflection gates at the work-day boundaries.`
  - `ReflectionGatingTests/morningGateOnSession()`
  - `ReflectionGatingTests/eveningGateOnLockout()`
  - `ReflectionGatingTests/saveResolvesGate()`
  - `ReflectionGatingTests/skipResolvesGate()`
- `Keep the morning reflection form mounted across one-second enforcement ticks.`
  - `DaybreakOverlayReconciliationTests/existingWindowKeepsContent()`
- `Allow keyboard focus in the borderless morning reflection window.`
  - `DaybreakOverlayReconciliationTests/daybreakWindowAcceptsKeyboardFocus()`
- `Persist user-authored reflection answers without losing their prompt snapshots or value types.`
  - `ReflectionModelTests/answersRoundTrip()`
  - `ReflectionStoreTests/roundTrip()`

## 17. Build Gating and Distribution Accuracy

- `The company-signed Studio development vehicle is identity-isolated from
personal Debug and Release, resolves bundled helpers without trusting a
conflicting environment, cannot perform machine-wide shutdown effects or
accept a remote lock while a live higher-priority app owns enforcement,
and uninstalls only its own state. Artifact and live signed-device proof
remain separate release gates.`
  - `CurfewFlavorTests/studioDevelopmentResolution()`
  - `CurfewFlavorTests/bundledHelperUsesContainingAppIdentity()`
  - `CurfewFlavorTests/studioMutableIdentitiesAreDisjoint()`
  - `StudioDevDaemonSafetyTests/liveOwnerDeniesRemoteLock()`
  - `StudioDevDaemonSafetyTests/staleHeartbeatCannotShutdown()`
  - `StudioDevDaemonSafetyTests/rootShutdownEffectsAreInert()`
  - `DaemonPlistTests/helperPlistsAreFlavorSpecific()`
  - `UninstallCoordinatorTests/studioDevelopmentUninstallTouchesOnlyItsOwnState()`
  - `UninstallCoordinatorTests/failedStudioRegistrationCleanupKeepsStateAndAppRunning()`
  - `PrivilegedHelperManagerTests/studioUninstallRegistrationCleanup()`
  - `BrowserNativeStartupTests/studioDevelopmentNeverClaimsChromeNativeHost()`
  - `TaskBrowserEnforcementPanelTests/studioDevelopmentExplainsChromeIsUnavailableOnlyHere()`
- `macOS account enrollment binds PKCE to the Curfew sync resource, stores
private material in Keychain, sends privacy-minimal generated enrollment,
preserves the user's normal browser session for existing passkeys, and
owns a claimed HTTPS OAuth callback through Associated Domains so the
authorization session can return without trusting a forgeable custom scheme,
and cannot mark sync ready before Recovery
Key acknowledgement or restore. First-device setup displays the Recovery Key
before uploading its envelope and resumes the exact acknowledged step after
a failure or relaunch.`
  - `AccountOAuthEnrollmentTests`
  - `AccountOAuthEnrollmentTests/browserSessionPreservesPasskeys()`
  - `AccountOAuthEnrollmentTests/settingsReportsAttachedWindow()`
  - `AccountOAuthEnrollmentTests/presentationUsesTriggeringSettingsWindow()`
  - `AccountOAuthEnrollmentTests/presentationRequiresSettingsWindow()`
  - `AccountOAuthEnrollmentTests/enrollmentSignInIsSingleFlight()`
  - `AccountEnrollmentRecoveryTests/deviceEnrollmentFailurePreservesSignInTruth()`
  - `AccountEnrollmentRecoveryTests/initialDeviceConnectionCanResumeAfterRelaunch()`
  - `AccountEnrollmentRecoveryTests/rejectedInitialConnectionCanReauthorize()`
  - `AccountEnrollmentRecoveryTests/missingInitialConnectionCredentialCanReauthorize()`
  - `AccountOAuthUserInfoTests/testWrongAccountCannotReplaceSavedOAuthCredentials()`
  - `AccountOAuthUserInfoTests/testSameAccountCanReplaceCredentialsAfterServerIdentityCheck()`
  - `AccountOAuthUserInfoTests/testFailedCredentialWriteDoesNotReplaceExistingAccountTokens()`
  - `AccountEnrollmentReauthorizationTests/sameAccountResumesSavedRegistration()`
  - `AccountEnrollmentReauthorizationTests/readyMacRenewsSameAccount()`
  - `AccountEnrollmentReauthorizationTests/browserCompletionFailureExplainsConnectionStage()`
  - `AccountEnrollmentReauthorizationTests/readyMacWithoutMatchingOwnerFailsClosed()`
  - `AccountEnrollmentReauthorizationTests/savedSettingsWithoutReadyMarkerRenewSafely()`
  - `AccountEnrollmentReauthorizationTests/duplicateReadyReconnectIsSingleFlight()`
  - `AccountEnrollmentReauthorizationTests/differentAccountCannotTakeOverSavedRegistration()`
  - `AccountEnrollmentReauthorizationTests/legacyCheckpointFailsClosed()`
  - `AccountEnrollmentReauthorizationTests/registeredMacResumesRecoveryWithSameAccount()`
  - `AccountEnrollmentReauthorizationTests/confirmationCanReauthorize()`
  - `AccountEnrollmentReauthorizationTests/existingKeyRestorationCanReauthorize()`
  - `NativeAccountCredentialRecoveryTests/testMissingAccessCredentialRequestsReauthorization()`
  - `AccountCheckpointIdentityTests/testPendingRegistrationKeepsTheOriginalAccountForSafeReauthorization()`
  - `AccountCheckpointIdentityTests/testLegacyRegisteredCheckpointUsesTheCoordinatorReceiptForReauthorization()`
  - `AccountCheckpointIdentityTests/testDisplayingRecoveryKeyKeepsTheRegisteredDeviceReceipt()`
  - `AccountCheckpointIdentityTests/testExistingKeyRecoveryKeepsAccountIdentityWithoutTheGeneratedKey()`
  - `AccountEnrollmentCompletionTests/testBrowserGrantToSavedRecoveryKeyToReadyKeepsTheReceipt()`
  - `AccountEnrollmentCompletionTests/testExistingEnvelopeKeepsAccountBindingForLaterKeyRestoration()`
  - `AccountEnrollmentRecoveryTests/wrongRecoveryKeyDoesNotRestartSignIn()`
  - `AccountEnrollmentRecoveryTests/postBrowserFailurePreservesBrowserSignInTruth()`
  - `AccountEnrollmentRecoveryTests/browserSignInLinkCanMoveToThePasskeyProfile()`
  - `AccountEnrollmentCancellationTests/missedBrowserCallbackCanBeRetriedWithoutRelaunch()`
  - `AccountEnrollmentCancellationTests/stalledTokenExchangeCanBeCancelled()`
  - `AccountEnrollmentCancellationTests/cancelAfterOAuthCompletionPreventsDeviceEnrollment()`
  - `AccountEnrollmentReauthorizationTests/cancelledReauthorizationRestoresSavedCredentials()`
  - `AccountEnrollmentReauthorizationTests/missingSavedTokenRequiresReauthorization(account:)`
  - `AccountLifecycleWiringTests/accountConnectionReportsStatusBeforeInitialSetup()`
  - `AccountOAuthUserInfoTests/testPartialCredentialWriteRestoresExistingAccountTokens()`
  - `AccountOAuthUserInfoTests/testFailedRollbackReportsUnavailableStorageAndClearsAccess()`
  - `AccountEnrollmentRecoveryTests/browserSignInLinkCleanupPreservesNewClipboardContents()`
  - `AccountEnrollmentRecoveryTests/browserSignInLinkClearsBeforeDeviceEnrollment()`
  - `AccountEnrollmentCopyTests/recoveryKeyCanBeCopied()`
  - `AccountEnrollmentCopyTests/recoveryKeyExportUsesOwnerOnlyFilePermissions()`
  - `AccountOAuthEnrollmentTests/callbackStateIsExact()`
  - `AccountOAuthEnrollmentTests/callbackIsClaimedHTTPS()`
  - `AccountOAuthExternalCallbackTests/externalBrowserCallbackRoutesByExactState()`
  - `AccountOAuthExternalCallbackTests/externalBrowserCallbackIsConsumedOnce()`
  - `AccountOAuthExternalCallbackTests/appDelegateForwardsExternalOAuthCallback()`
  - `AccountOAuthUniversalLinkActivityTests/appDelegateRoutesUniversalLinkActivity()`
  - `AccountOAuthUniversalLinkActivityTests/alternatePortIsNotTheClaimedOrigin()`
  - `AccountEnrollmentRecoveryTests/registeredMacResumesWithoutSigningInAgain()`
  - `AccountEnrollmentRecoveryTests/recoveryRetryFailureStaysAtTheRecoveryStep()`
  - `AccountEnrollmentRecoveryTests/recoveryRetryIsSingleFlight()`
  - `AccountEnrollmentStorageRecoveryTests/unreadableEnrollmentFailsClosed()`
  - `AccountEnrollmentStorageRecoveryTests/malformedEnrollmentFailsClosed(account:)`
  - `AccountEnrollmentStorageRecoveryTests/storageRetryRestoresPendingStep()`
  - `AccountEnrollmentStorageRecoveryTests/storageRetryWithNoCheckpointReturnsAccountFree()`
  - `AccountOAuthEnrollmentTests/authenticationSessionIsSingleFlight()`
  - `AccountEncryptionTests/testRegisteredDeviceRecoverySetupSurvivesRelaunchAsResumable()`
  - `NativeAccountSyncTransportTests/testDeviceRegistrationShowsRecoveryKeyBeforeRecoveryUpload()`
  - `NativeAccountSyncTransportTests/testAmbiguousRegistrationResponseResumesTheExactDeviceWithoutOAuth()`
  - `NativeAccountSyncTransportTests/testInitialDeviceConnectionRefreshesExpiredGrantBeforeRegistration()`
  - `NativeAccountSyncTransportTests/testOpaqueAccessTokenKeepsFailedRegistrationReauthorizable()`
  - `AccountEncryptionTests/testPendingDeviceRegistrationSurvivesBeforeCoordinatorResponse()`
  - `AccountEncryptionTests/testCompletedEnrollmentSurvivesRelaunchUntilSettingsPersist()`
  - `UninstallCoordinatorTests/productionUninstallIncludesLegacyCoordinatorCredential()`
  - `UninstallCoordinatorTests/developmentUninstallPreservesLegacyProductionCredential()`
  - `UninstallCoordinatorTests/uninstallErasesFlavorScopedAccountKeychainState()`
  - `UninstallCoordinatorTests/completedUninstallTerminatesAfterPresentingTheOutcome()`
  - `AppConfigurationTests/hostAppOwnsOAuthCallbackScheme()`
  - `NativeAccountSyncTransportTests`
  - `AccountEncryptionTests`
- `Settings presents phone-based account enrollment before local desktop AI
setup, and local AI copy describes its real read/write and reflection-sharing
boundary without promising remote unlock or bypass authority.`
  - `GettingStartedCopyTests/localAISetupCopyIsTruthfulAndPlain()`
  - `AIConsentPolicyTests/policyCopyMatchesLocalToolAuthority()`
  - `MCPGatingTests/standaloneServerUsesPersistedAccessSetting()`
  - `CurfewMCPAccessTests/disabledAccessClosesBothDispatcherPaths()`
- `An enrolled Mac reports the live remote connection state without claiming
that enrollment alone means remote control is working or enabled. A rejected
account connection offers same-account sign-in without replacing the enrolled
device, and a missing privileged helper is shown as a remote-lock blocker.`
  - `AccountConnectionPresentationTests/statesStayPlainAndAccurate()`
  - `AccountConnectionPresentationTests/rejectedAccountStatusOffersRepair()`
  - `PrivilegedHelperManagerTests/daemonReadinessRequiresFreshHeartbeat()`
  - `PrivilegedHelperManagerTests/studioRemoteReadinessRespectsHigherPriorityOwner()`
  - `AccountStatusSyncTests/testSuccessfulAuthenticatedPollMarksTheAccountConnectionSynchronized()`
  - `AccountStatusSyncTests/testReadOnlyPollDoesNotClaimPendingEncryptedChangesWereSaved()`
  - `AccountStatusSyncTests/testPendingEncryptedChangesSurviveOfflineRecovery()`
  - `AccountStatusSyncTests/testPendingEncryptedChangesSurviveRejectedRecovery()`
  - `AccountStatusSyncTests/testNetworkFailureMarksTheAccountConnectionOffline()`
  - `NativeAccountSyncTransportTests/testPollClearsAnOverrideAndReportsAHealthyConnectionWithoutAWakeCampaign()`
  - `NativeAccountSyncTransportTests/testOverrideFailureCannotBeOverwrittenByAHealthyAccountPoll()`
    Both positive callbacks must complete; the inverted healthy callback remains
    absent through the full bounded wait. The bound tolerates parallel test-host
    scheduling and does not assert product polling latency.
  - `NativeAccountSyncTransportTests/testRootKeyDistributionFailureCannotBeOverwrittenByAHealthyAccountPoll()`
  - `NativeAccountSyncTransportTests/testFailedStatusPublicationRemainsUnhealthyAfterSuccessfulPolls()`
  - `NativeAccountSyncTransportTests/testOlderStatusSuccessCannotOverwriteTheLatestStatusFailure()`
    Both wait for actual fixture callbacks with a hosted-runner scheduling
    allowance; the assertions still require initial health followed by the
    correct failed-publication state, not a particular network latency.
  - `NativeAccountSyncTransportTests/testReconnectIgnoresFailureFromThePreviousPollingSession()`
  - `NativeAccountSyncTransportTests/testRejectedRefreshTokenRequiresSignInInsteadOfReportingOffline()`
- `Returning from System Settings refreshes live Accessibility trust even when
Curfew's enforcement timer is off.`
  - `EnforcementHealthWiringTests/appActivationRefreshesAccessibilityTrustWithoutEnforcementTimer()`
- `The Dev app's Debug configuration selects one closed-world staging endpoint
set for account UI, OAuth, sync, MCP, daemon command-key trust, and account-key
Keychain storage without a manual build override; Release selects production,
and account copy explains that phone locking is a per-device opt-in.`
  - `AccountOAuthEnrollmentTests/stagingEndpointsStayIsolated()`
  - `AccountOAuthEnrollmentTests/currentEndpointsFollowBuildFlag()`
  - `AccountEnrollmentCopyTests/remoteControlIsPlainAndOptIn()`
  - `CurfewFlavorTests/derivedValues()`
  - `SharedPathsTests/privilegedStateIsFlavorSpecific()`
  - `DaemonPlistTests/helperPlistsAreFlavorSpecific()`
  - `scripts/release-entitlements.test.mjs` (`a staging build compiles the app and every embedded tool for the same service boundary`)
- `Both the app project and command-line package consume the same immutable
pre-1.0 Curfew protocol release.`
  - `swift package resolve`
  - `xcodebuild -resolvePackageDependencies -project Curfew.xcodeproj -scheme Curfew`
  - `CurfewProtocolBridgeTests/testReleasedUnlockTargetScopesRemainDistinct()`
  - `curfew-sync/tests/mcp.test.ts` (published pending-unlock discovery is caller-isolated and paginated)
  - `scripts/release-entitlements.test.mjs` (`app and command-line tools pin the same exact 0.0.x protocol release`)
- `Every user-facing Curfew release surface uses the same version in the 0.0.x line.`
  - `scripts/release-entitlements.test.mjs` (`every user-facing release version is the same 0.0.x version`)
- `Signed app builds sign every embedded CLI/helper with the host identity,
while explicitly unsigned CI builds remain buildable.`
  - `AppConfigurationBehaviorTests/bundledDaemonUsesHostSigningIdentity()`
  - `scripts/release-entitlements.test.mjs` (`unsigned CI builds skip embedded tool signing`)
  - `scripts/release-entitlements.test.mjs` (`interactive builds reject an unresolved signing identity before TCC can mislead`)
- `An unlocked enrolled Mac periodically wakes its privileged daemon, accepts
only a coordinator-signed command for the enrolled account/device, and makes
the authenticated remote deadline visible to the existing enforcement loop.`
  - `DaemonPlistTests`
  - `RemoteCommandVerifierTests`
  - `RemoteCommandInboxStoreTests`
  - `RemoteCommandInboxStoreTests/embeddedCursorMustMatchEnumeratedFilename()`
  - `RemoteCommandInboxStoreTests/poisonPrefixCannotPermanentlyStarveCommands()`
  - `RemoteCommandInboxStoreTests/directoryPoisonCannotPermanentlyStarveCommands()`
  - `DaemonRemoteCommandControllerTests`
  - `DaemonCommandBackendTests/localBackendShadowsDeadline()`
  - `DaemonCommandBackendTests/remoteBackendOwnsTransportAndDeadline()`
  - `DaemonCommandBackendTests/backendSetIsolatesFailures()`
  - `DaemonCommandBackendTests/synchronizationFailurePreservesDurableDeadline()`
  - `DaemonCommandBackendReadTests/releasedLocalDeadlinePreservesRemote()` (headless package test; read-only composition never synchronizes transports)
  - `DaemonLockoutDeadlineResolverTests`
  - `AccountLifecycleWiringTests/authenticatedRemoteResultPresentsLockout()`
  - `swift build --product curfew-daemon`
  - `AppConfigurationTests/bundledDaemonUsesHostSigningIdentity()`
- `A coordinator-authorized remote override temporarily releases scheduled and
daemon-issued Curfew lockouts for its exact enrolled device, preserves both
ordinary and wake-campaign durable deadlines for re-lock, and clears locally
when the authenticated coordinator reports that no override remains active.`
  - `AccountLifecycleWiringTests/authenticatedAccountOverrideReleasesRemoteDeadline()`
  - `AccountLifecycleWiringTests/authenticatedAccountOverrideMirrorsDaemonRelease()`
  - `AccountLifecycleWiringTests/directOverrideExpiryPreservesRemoteCommandDeadline()`
  - `AccountLifecycleWiringTests/revokedAccountOverrideRestoresWakeDeadline()`
  - `BreakGlassStoreTests/boundedReleaseExpiresAtGrantDeadline()`
  - `BreakGlassStoreTests/boundedReleasePredatingLockoutRemainsActive()`
  - `BreakGlassStoreTests/coordinatorReleaseRequiresBoundedRemoteGrant()`
  - `NativeAccountSyncTransportTests/testPollClearsAnOverrideThatIsNoLongerActive()`
  - `NativeAccountSyncTransportTests/testPollClearsAnOverrideWhenWakeStatusFails()`
  - `NativeAccountSyncTransportTests/testPollDeliversCoordinatorOverrideWithFractionalTimestamp()`
  - `NativeAccountSyncMappingTests/testRemoteOverrideMappingAcceptsProtocolUTCPrecisionRange()`
  - `NativeAccountSyncOverrideCadenceTests/testOverridePollingContinuesWhileWakeStatusHangs()`
  - `NativeAccountSyncOverrideCadenceTests/testStaggeredStaleTokenResponsesShareOneRefreshGeneration()`
  - `AccountWakeReleaseTests/testOnlyCurrentAuthorizedOverrideCanReleaseThisDevice()`
- `A remote command must use the released lock-device wire kind and exactly
match the status version and schedule digest most recently published by this
Mac; missing or stale eligibility cannot create a deadline.`
  - `RemoteCommandVerifierTests/acceptsValidES256Command()`
  - `DaemonRemoteCommandControllerTests/rejectsCommandWithoutEligibilitySnapshot()`
  - `DaemonRemoteCommandControllerTests/rejectsStaleStatusVersion()`
  - `DaemonRemoteCommandControllerTests/rejectsStaleScheduleDigest()`
  - `NativeAccountSyncTransportTests/testStatusPublicationRecordsTheExactLocalEligibilitySnapshot()`
- `A daemon terminal result maps exactly to the released 0.0.9 result shape,
is acknowledged and published before another command fetch, and stays in the
durable outbox until the daemon consumes an exact publication acknowledgement.`
  - `NativeAccountSyncMappingTests/testDaemonResultMapsExactlyToReleasedProtocol()`
  - `NativeAccountSyncTransportTests/testPollPublishesDaemonResultBeforeFetchingMoreCommands()`
  - `RemoteCommandInboxStoreTests/resultExchangeRoundTripsDurably()`
  - `RemoteCommandInboxStoreTests/malformedAcknowledgementIsQuarantined()`
  - `DaemonRemoteCommandControllerTests/backendReconcilesResultExchange()`
  - `DaemonRemoteCommandControllerTests/rejectsMismatchedResultAcknowledgement()`
- `The root daemon never follows a user-replaceable inbox/result/acknowledgement
symlink and rejects exchange directories not owned by root in production.`
  - `RemoteCommandInboxStoreTests`
  - `RemoteCommandInboxStoreTests/rejectsNonRootOwnedResultExchangeDirectory()`
  - `SharedPathsTests`
- `Durable deadlines are replaced atomically with private permissions, and
model tests never write synthetic lockouts into the developer's protected
Application Support directory.`
  - `LockoutDeadlineStoreTests/saveReplacesTheRecordWithPrivatePermissions()`
  - `AuditGrantWiringTests`
  - `AuditWiringTests`
  - `CurfewTests/enforcementArmsOnlyAfterSetupCompletion()`
  - `SetupUXTests/completeOnboardingFlowUpdatesState()`
- `The public static MCP guide and the repository-owned Mintlify source give
the same correct Claude Desktop configuration and permissions boundary until
Mintlify is intentionally published.`
  - Manual review of `landing/src/pages/docs.astro` and `web/docs/mcp-guide.mdx`
  - Browser review of the deployed static MCP guide (external launch proof)
  - Verify the static guide retains its documentation navigation and readable
    article layout at desktop and mobile widths
- `Marketing capture targets only the fixture process and never captures the
desktop as a fallback.`
  - Review `scripts/capture-marketing.sh` and `scripts/window-id.swift` before
    running a local marketing capture
- `Hide deferred integration panels in default builds until their feature flags are enabled.`
  - `FeatureFlagTests/deferredPanelsAreHiddenByDefault()`
  - `DeferredIntegrationVisibilityTests/visiblePanelsFollowEnabledFlags()`
- `v0.1 enables WidgetKit, MCP, and the authenticated helper while CloudKit and Calendar remain dormant.`
  - `FeatureFlagTests/shippingV1ExcludesPreviewIntegrations()`
- `The signed v0.1 Release omits CloudKit and APNs entitlements.`
  - `scripts/release-entitlements.test.mjs`
- `Sparkle is required and its update command is available in the shipping app.`
  - `CurfewUpdaterTests/updateAvailabilityMatchesLinkedFramework()`
- `A conservative v0.1 tag release uploads only its notarized DMG; it cannot
reference an appcast that Sparkle intentionally did not generate.`
  - `scripts/release-entitlements.test.mjs`
- `The forward-looking PRD and release checklist distinguish the core-only
v0.1 scope from deferred CloudKit, WidgetKit, Calendar, privileged-helper,
and Sparkle work.`
  - `scripts/release-entitlements.test.mjs`
- `CI screenshot capture uses unsigned Xcode settings so hosted macOS runners
produce and upload the MarketingCapture PNG artifacts, and a failed UI test
fails the job instead of silently exporting misleading images. On a Settings
scene failure, the test logs the demo app accessibility tree and CI retains
the result bundle for diagnosis; only synthetic fixture account state is
present.`
  - `scripts/release-entitlements.test.mjs`
  - `scripts/extract-screenshots.test.mjs`
  - `AppSettingsRoutingTests/settingsRouteUsesSceneAction()`
  - `AppSettingsRoutingTests/earlySettingsRequestWaitsForScene()`
  - `MarketingCaptureTests/testCaptureSettings()`
  - `scripts/extract-screenshots.sh` (local and hosted runtime coverage)
- `Stripe test-mode staging uses an isolated curfew-prefixed Hypertext Studio
hostname and rejects alternate Worker hostname conventions.`
  - `scripts/license-worker.test.mjs`
- `A Stripe Sandbox checkout can exercise the isolated issuer without a real
card or production endpoint; webhook delivery and subsequent session-license
retrieval are recorded as an operator-run staging proof.`
  - `Documentation/license-worker-bootstrap.md` (operator procedure)
  - Stripe Sandbox + isolated staging Worker runtime evidence (external)
- `Operator documentation names only the envelope-v2 Worker bootstrap and
cannot reintroduce a legacy deployment path.`
  - `scripts/license-worker-documentation.test.mjs`
- `Initial-release app surfaces do not offer a hosted checkout until a release
explicitly provides one.`
  - `PurchaseAvailabilityTests/checkoutIsUnavailable()`
- `Every public Curfew page exposes the same optional account entry point and
the macOS download surface describes Android as coming soon.`
  - `scripts/landing-contract.test.mjs`
- `Published legal copy distinguishes local data, end-to-end encrypted account
content, unavoidable metadata, sign-in backup codes, the Curfew Recovery Key,
Stripe payment processing, retention, export/deletion, and audited remote unlocks.`
  - `scripts/landing-contract.test.mjs`
- `Curfew source, configuration, and documentation cannot reintroduce the
retired apex or a service hostname outside the curfew-*.hypertext.studio convention.`
  - `scripts/landing-contract.test.mjs`

## 18. License issuer envelope v2

- `Embed the provisioned Ed25519 public key for the external Worker signing
seed, including a recovery rotation whenever no retained signer can be
matched or a signer is exposed and must be discarded before deployment.`
  - `LicenseEnvelopeContractTests/embedsProvisionedPublicKey()`
- `Decode and enforce Curfew Plus subscription claims while retaining legacy lifetime continuity.`
  - `LicenseEnvelopeContractTests/decodesCurfewPlusSubscriptionEnvelope()`
- `Sign the decoded JSON payload for the Worker envelope rather than the base64url text.`
  - `web/worker/test/crypto.test.ts`
- `Generate private signing material only into a caller-selected mode-600 path.`
  - `scripts/license-worker.test.mjs`
- `Render a caller-owned Worker config whose entry point still resolves from
the fresh clone.`
  - `scripts/license-worker.test.mjs`

## 19. On-device presence detection

- `Cross HID idleness with a camera person signal into working / present-but-idle
/ absent, and an honest unknown when there is no camera signal.`
  - `PresenceFusionTests/hidActivityWinsOutright()`
  - `PresenceFusionTests/idleWithPersonIsPresentButIdle()`
  - `PresenceFusionTests/idleWithoutPersonIsAbsent()`
  - `PresenceFusionTests/idleWithoutCameraIsUnknown()`
  - `PresenceFusionTests/knownPresenceIsNarrow()`
  - `PresenceMonitorTests/presentButIdleIsReported()`
  - `PresenceMonitorTests/absentIsReported()`
  - `PresenceMonitorTests/inputBeatsAnEmptyFrame()`
- `A stale camera reading decays to "no signal" rather than pinning a verdict,
and a future-dated reading is never treated as fresh.`
  - `PresenceFusionTests/staleObservationDecaysToUnavailable()`
  - `PresenceFusionTests/neverObservedIsNeverFresh()`
  - `PresenceFusionTests/futureObservationIsNotFresh()`
  - `PresenceMonitorTests/staleReadingFallsBackToUnknown()`
- `The camera runs only when the user's setting is on and macOS reports access
granted, and stops immediately when either stops being true.`
  - `PresenceMonitorTests/disabledCameraNeverStarts()`
  - `PresenceMonitorTests/unauthorizedCameraNeverStarts()`
  - `PresenceMonitorTests/enabledCameraStartsOnce()`
  - `PresenceMonitorTests/disablingStopsTheCamera()`
  - `PresenceMonitorTests/revokedAuthorizationStopsTheCamera()`
  - `PresenceMonitorTests/shutDownStopsTheCamera()`
  - `PresenceAuditWiringTests/defaultModelNeverStartsTheCamera()`
  - `PresenceAuditWiringTests/settingDrivesTheCamera()`
  - `PresenceAuditWiringTests/disablingIsImmediate()`
- `Presence detection ships off and cannot be turned on by an upgrade, a partial
settings payload, or a refused camera prompt.`
  - `PresenceDetectionPolicyTests/cameraIsOffByDefault()`
  - `PresenceDetectionPolicyTests/legacySettingsDecodeWithCameraOff()`
  - `PresenceDetectionPolicyTests/partialPayloadDecodesWithCameraOff()`
  - `PresenceDetectionPolicyTests/presenceRoundTrips()`
  - `PresenceAuditWiringTests/refusedAccessDoesNotPersistIntent()`
  - `PresenceAuditWiringTests/grantedAccessPersistsIntent()`
- `A camera that will not open is reported as stalled rather than as running.`
  - `PresenceMonitorTests/failedOpenIsReportedHonestly()`
- `Warn a sustained present-but-idle user during working hours only — never at
an empty chair, never during lockout or a day off, and never more than once
per repeat window.`
  - `DistractionWarningPolicyTests/sustainedDistractionWarns()`
  - `DistractionWarningPolicyTests/otherStatesHold()`
  - `DistractionWarningPolicyTests/ineligiblePhasesHold()`
  - `DistractionWarningPolicyTests/warningPhaseIsEligible()`
  - `DistractionWarningPolicyTests/briefPauseHolds()`
  - `DistractionWarningPolicyTests/repeatWindowHolds()`
  - `DistractionWarningPolicyTests/disabledHolds()`
  - `DistractionWarningPolicyTests/disabledOutranksEverything()`
  - `DistractionWarningPolicyTests/windowsAreClamped()`
  - `PresenceDetectionPolicyTests/derivedPolicyIsClamped()`
  - `PresenceAuditWiringTests/sustainedDistractionIsNudgedOnce()`
  - `PresenceAuditWiringTests/briefPauseStaysSilent()`
  - `PresenceAuditWiringTests/noNudgeDuringLockout()`
  - `PresenceAuditWiringTests/nudgeSwitchIsIndependent()`
  - `PresenceAuditWiringTests/noNudgeWithoutTheCamera()`
- `Record presence transitions, camera windows, and consent changes in the audit
log — and never an image.`
  - `PresenceAuditWiringTests/fusedPresenceIsRecorded()`
  - `PresenceAuditWiringTests/legacyPresenceRecordSurvives()`
  - `PresenceAuditWiringTests/authorizationChangesAreRecorded()`
  - `PresenceAuditWiringTests/presenceRecordsCarryNoImagery()`
  - `PresenceMonitorTests/transitionsAreDeduplicated()`
  - `PresenceMonitorTests/secondsInStateTracksTheTransition()`

## 20. Task-scoped browser policy and Docket client

- `URL review never receives credentials, queries, fragments, default ports,
unsupported schemes, or unresolved dot segments.`
  - `BrowserWorkPolicyTests/destinationNormalizationRemovesPrivateParts()`
  - `BrowserWorkPolicyTests/destinationNormalizationResolvesDotSegments()`
  - `BrowserWorkPolicyTests/destinationNormalizationRejectsOtherSchemes()`
  - `BrowserWorkPolicyTests/pathScopeRejectsUnnormalizedValues(value:)`
  - `BrowserWorkPolicyTests/originScopeRejectsUnnormalizedValues(value:)`
  - `BrowserWorkPolicyTests/rootPathPrefixHasOriginWideSemantics()`
  - `BrowserWorkPolicyTests/crossOriginGrantIsRejected()`
- `A session allowlist is the union of the Docket origin, task references, and
exact task, project, or label mappings.`
  - `BrowserWorkPolicyTests/initialPolicyUsesEveryTaskOwnedSource()`
- `Idle timer state retains enforcement, while a task switch or terminal task
state revokes the old session and its grants.`
  - `BrowserWorkPolicyTests/idleTrackingRetainsTask()`
  - `BrowserWorkPolicyTests/switchingTaskRevokesGrants()`
  - `BrowserWorkPolicyTests/terminalTaskEndsSession(stateType:)`
  - `BrowserWorkPolicyTests/differentTerminalTaskEndsSession()`
  - `BrowserWorkPolicyTests/archiveTimestampEndsSession()`
- `A grant expires after 30 minutes, including after a cached policy is restored.
A denial blocks review for five minutes.`
  - `BrowserWorkPolicyTests/grantExpiresAfterThirtyMinutes()`
  - `BrowserWorkPolicyTests/cachedPolicyExpiresTemporaryAccess()`
  - `BrowserWorkPolicyTests/denialCreatesFiveMinuteCooldown()`
- `One 15-minute break is available for each paused or idle transition. It
cannot renew until tracking resumes, and resume cancels an active break.`
  - `BrowserWorkPolicyTests/breakEligibilityAndExpiry()`
  - `BrowserWorkPolicyTests/breakCannotRenewWithoutResuming()`
  - `BrowserWorkPolicyTests/resumeCancelsBreak()`
  - `BrowserWorkPolicyTests/pausedToIdleCreatesOneBreakEligibility()`
  - `BrowserWorkPolicyTests/idleToPausedCreatesOneBreakEligibility()`
- `Unknown destinations fail closed during Docket or Athena failure, and stale
Docket observations cannot restore old work.`
  - `BrowserWorkPolicyTests/unavailableDocketFailsClosed()`
  - `BrowserWorkPolicyTests/staleResponseIsIgnored()`
  - `DocketBrowserPolicyClientTests/reviewFailureFailsClosed()`
  - `DocketBrowserPolicyClientTests/coordinatorRejectsStaleResponse()`
  - `DocketBrowserPolicyClientTests/exactTaskReadDoesNotAdvanceActiveWorkWatermark()`
  - `DocketBrowserPolicyClientTests/taskSwitchInvalidatesReviewResult(kind:)`
  - `DocketBrowserPolicyClientTests/missingTaskResourceFailsClosed()`
  - `DocketBrowserPolicyClientTests/unauthorizedTaskResourceFailsClosed()`
- `Curfew registers and reuses a Docket OAuth client, stores tokens separately,
refreshes rotating credentials, and can recover from a stored refresh token
when the access-token record is incomplete. AuthenticationServices matches
the exact flavor-specific custom callback scheme.`
  - `DocketCredentialStoreTests/loadsRefreshTokenIndependently()`
  - `DocketBrowserPolicyClientTests/oauthRequestUsesSeparateDocketScopes()`
  - `DocketBrowserPolicyClientTests/oauthRegistrationIsPersistedAndReused()`
  - `DocketBrowserPolicyClientTests/oauthRefreshRotatesCredentials()`
  - `DocketBrowserPolicyClientTests/oauthCallbackRejectsDuplicateParameters(value:)`
  - `DocketBrowserPolicyClientTests/coordinatorRefreshesAfterUnauthorized()`
  - `DocketBrowserPolicyClientTests/coordinatorDoesNotLoopOnSecondUnauthorized()`
- `The production transport sends MCP initialize, initialized notification,
resource-read, and destination-review JSON-RPC messages.`
  - `DocketBrowserPolicyClientTests/httpTransportUsesDocketMCPShapes()`
  - `DocketBrowserPolicyClientTests/activeWorkDecodingUsesPublicContract()`
  - `DocketBrowserPolicyClientTests/mcpRejectsInvalidSSEDataCardinality(frame:)`
  - `DocketBrowserPolicyClientTests/mcpRejectsMismatchedResponseID()`
  - `DocketBrowserPolicyClientTests/mcpRequiresJSONRPCVersionOnEveryResponse()`
  - `DocketBrowserPolicyClientTests/mcpRequiresNegotiatedProtocolVersion(protocolVersion:)`
  - `DocketBrowserPolicyClientTests/reviewRejectsNonDisjointOrEmptyDecision(value:)`
  - `DocketBrowserPolicyClientTests/concurrentFirstCallsCoalesceInitialization()`
  - `DocketBrowserPolicyClientTests/concurrentCallsUseCapturedRequestIDs()`
  - `DocketBrowserPolicyClientTests/taskResourceDecodesArchivedAt()`
  - `DocketBrowserPolicyClientTests/mcpReinitializesAfterOneDeadSession()`
  - `DocketBrowserPolicyClientTests/mcpDoesNotLoopOnSecondDeadSession()`
  - `DocketBrowserPolicyClientTests/oauthRegistrationRejectsOversizedResponse()`
  - `DocketBrowserPolicyClientTests/oauthTokenExchangeRejectsOversizedResponse()`
  - `DocketBrowserPolicyClientTests/mcpRejectsOversizedResponse()`
- `The coordinator polls at 30 seconds while idle and five seconds while it
retains work. It reads the retained task after Docket reports idle.`
  - `DocketBrowserPolicyClientTests/pollCadenceTracksRetainedSession()`
  - `DocketBrowserPolicyClientTests/idleObservationChecksTerminalTask()`
  - `DocketBrowserPolicyClientTests/idleObservationChecksArchivedTask()`
  - `DocketBrowserPolicyClientTests/nullTaskObservationChecksArchivedTask(tracking:)`
  - `DocketBrowserPolicyClientTests/failedNullTaskReadRetainsEnforcement(tracking:)`
  - `BrowserNativeLifecycleTests/restartIdlePollClearsACompletedOrCanceledRetainedTask(stateType:)`
  - `BrowserNativeLifecycleTests/restartIdlePollClearsAnArchivedRetainedTask()`
  - `BrowserNativeLifecycleTests/restartIdlePollKeepsANonterminalRetainedTaskFailClosed()`
  - `BrowserNativeLifecycleTests/restartTaskReadFailureKeepsTheRetainedPolicy(error:)`
  - `BrowserNativeLifecycleTests/oldSignedPolicyWithoutSessionIdentityRemainsFailClosed()`
  - `DocketBrowserPolicyClientTests/destinationReviewUsesNormalizedPayload()`
- `Settings records setup once, reports current health, and gates enforcement
until both Docket and Chrome have connected.`
  - `BrowserIntegrationSettingsStoreTests/setupFactsAndMappingsPersist()`
  - `BrowserIntegrationSettingsStoreTests/setupGateRequiresBothConnections()`
  - `TaskBrowserEnforcementViewModelTests/freshSetupIsReady()`
  - `TaskBrowserEnforcementViewModelTests/staleHeartbeatIsUnhealthy()`
  - `TaskBrowserEnforcementViewModelTests/missingHeartbeatIsNever()`
  - `TaskBrowserEnforcementViewModelTests/missingSetupDisablesToggle()`
  - `DocketBrowserPolicyClientTests/authenticatedIdlePollRecordsSetupSuccess()`
- `The panel drives policy disable and restore, local mapping changes, one
paused-session break, and Docket connect and disconnect.`
  - `BrowserNativeLifecycleTests/disablingEnforcementClearsAndReenablingRestoresTheRetainedPolicy()`
  - `TaskBrowserEnforcementControllerTests/controllerDrivesPanelActions()`
  - `TaskBrowserEnforcementPanelTests/panelCopyStaysTaskScoped()`
  - `CurfewUITests/testTaskBrowserEnforcementPanelActions()`
- `Development capture fixtures never enter the production blocker output.`
  - `DemoFixtureTests/browserDemoState()`
  - `blocker-state.test.ts` checks the explicit development fixture state.
  - `build.test.ts` checks that production output omits the fixture task.
- `Browser policy snapshots expose only the current task ID and title. They keep
expiring grants separate from base scopes and evaluate temporary access at the
caller's current time.`
  - `BrowserWorkPolicyTests/snapshotSerializationOmitsDocketTaskContext()`
  - `BrowserWorkPolicyTests/cachedPolicyExpiresTemporaryAccess()`

## 19. UI simplification and visual acceptance

- Task-based Settings and compatible identifiers:
  - `SettingsSectionTests/sectionSet()`
  - `CurfewUITests/testSettingsUsesSidebarAndShowsOnlyRelevantControls`
  - `CurfewUITests/testMinimumSettingsWindowRetainsAllConsentChoices`
- Plain-language consent, readiness, and shutdown:
  - `AIConsentPolicyTests/consentLabelsArePlainLanguage()`
  - `EnforcementHealthTests` and `SystemSurfaceBehaviorTests`
  - `AutoShutdownConfigurationTests/shutdownCountdownStatusLine()`
  - `CurfewUITests/testOffStateDoesNotPromiseAnActiveLock`
  - `CurfewUITests/testReadyFixtureDoesNotImplyCurfewIsOn`
- Setup gating, conditional schedule controls, assistant feedback:
  - `CurfewUITests/testSetupScheduleChoiceIsExplicitAndGatesAccess`
    checks the explicit choice and that step 2 cannot continue without
    Accessibility.
  - `CurfewUITests/testScheduleHidesTimeControlsForDaysOff`
  - `CurfewUITests/testAssistantSetupShowsCopyFeedback`
    targets the native checkbox before checking policy and copy feedback.
  - `CurfewUITests/testPromptEditorDoesNotAdvertiseFutureFeatures`
- Capture safety and visual evidence:
  - `DemoFixtureTests/demoModelCannotArmEnforcement()`
  - `DemoFixtureTests/demoScheduleEditsCannotEnterEnforcementCycle()`
  - `DemoFixtureTests/menuBarOffCopyIsHonest()`
  - `CurfewUITests/testReviewOpensPendingRequestAndDenyDismissesIt`
  - `CurfewUITests/testExhaustedOverridesExplainWhyEntryIsUnavailable`
  - `MarketingCaptureTests` asserts fixture window/overlay identity before capture.
  - `testCaptureSettingsMatrix` selects the explicit healthy `ready` fixture;
    `testCaptureCriticalStateMatrix`, `testCaptureDistinctSettingsStates`, and
    `testCaptureMenuBar` retain separate degraded-health and repair-action checks.
    Zero budgets are asserted on both native weekly-limit steppers. Calendar and
    reflection captures assert the current permission guidance and prompt editor.
    These test-only corrections preserve app behavior; a passing full graphical
    sweep and inspection of its rendered captures remain required.
  - Existing policy, MCP signing/consent, schedule, budget, override, and license
    tests remain the behavior regression gate; screenshots do not replace them.

- Settings polish and sentence-case labels:
  - `SettingsTypographyTests/noAllCapsOverlines()` protects the presentation sources
    from forced casing and letterspaced overlines.
  - `CurfewUITests/testGeneralKeepsNavigationAndSetupInView`
  - `CurfewUITests/testGeneralPermissionFailureFitsMinimumWindow`

- Shared disabled and Reduce Motion button feedback:
  - `ButtonFeedbackTests/disabledFeedback()`
  - `ButtonFeedbackTests/reducedMotionFeedback()`
  - `ButtonFeedbackTests/enabledFeedback()`

- Native Settings navigation and reliable lower-position captures:
  - `CurfewUITests/testSettingsSidebarSupportsArrowKeys`
  - `CurfewUITests/testManageAIAccessAlwaysOpensConnections`
    checks stable page destinations across repeated opens, independently of
    permission-dependent status content.
  - `MarketingCaptureTests/scrollToBottom` targets the detail pane, asserts its
    vertical position is at the bottom, or proves lower content fits without a bar.

- Keep degraded General controls visible without repeating the helper error:
  - `CurfewUITests/testGeneralHelperFailureFitsMinimumWindow`
- Explain assistant read access before its toggle is enabled:
  - `CurfewUITests/testAssistantReadAccessIsExplainedBeforeEnabling`
    matches the complete explanation through an exact predicate, avoiding
    XCTest's identifier-length limit without shortening the consent check.

- Capture the actual warning timer instead of the desktop:
  - `MarketingCaptureTests/testCaptureOverlays` asserts `warning-timer` and
    `warning-countdown` before capturing the borderless container.
  - `CurfewUITests/testWarningAndLockoutPresentation` retains countdown semantics.

- Capture state assertions use a frozen accessibility tree; native disclosure
  expansion and destructive-dialog cancellation are asserted before capture.
  Critical-state and overlay suites must retain their results with the image
  gallery. State and assistive-technology coverage is defined in
  `Documentation/ui-state-review.md`.

- Unified app theme:
  - `ThemeConsistencyTests/textContrast`: body, secondary, and link text meet
    4.5:1 on shared canvas/card/muted surfaces in Aqua and Dark Aqua.
  - `ThemeConsistencyTests/sharedPalette`: Settings and sky controls consume
    shared palette roles; no separate gray sidebar tint.
  - All capture suites are rerun for global palette changes; visual acceptance
    remains separate from numerical contrast checks.

- Background-only theme verification (`scripts/test-theme-background.sh`):
  - `ThemeConsistencyTests/filledActionContrast`: white labels meet 4.5:1 in
    both appearances.
  - `ThemeConsistencyTests/atmosphericContrast`: night gradient stops preserve
    4.5:1 text and 3:1 icon contrast.
  - `ThemeConsistencyTests/nativeAccentConsistency`: asset RGB values remain
    aligned with resolved filled-control tokens in Aqua and Dark Aqua.
  - `ThemeConsistencyTests/noViewColorLiterals`: flags view-level RGB constructors
    outside the two palette definitions; failing-first proof catches the warning
    and static lockout's former independent colors.
  - Existing contrast coverage now includes sidebar canvas and warning text.
  - The generated package compiles actual symlinked source files; it excludes
    the app entry point, UI test bundle, and permission/enforcement model startup.
    It is targeted verification, not the full application unit suite.

- `ThemeConsistencyTests/reflectionInputContrast`: normal/reduced-transparency
  input backings keep primary and supporting text above 4.5:1 even over white.
- `ThemeConsistencyTests/progressContrast`: the hold progress wash retains
  filled-control label contrast in both appearances. These checks composite
  alpha before computing luminance; they do not ignore supporting-text opacity.
- Architecture guards also reject generic secondary overrides and one-off
  white-opacity reflection text, so those screens consume the tested roles.

## Current-main integration coverage

- `ModuleBoundaryTests`: app-facing credential and browser interfaces remain
  accessible across the shared-library boundary; background Keychain query
  contexts forbid interaction. No real credentials are read or changed.
- `DaemonIdentityIntegrationTests`: stable lockout/campaign identity through
  resolution and coding; replayed remote result identity; flavor-specific signing
  requirements and unsigned/invalid team rejection.
- `AuthenticatedDaemonControlTests`: strengthening-only local arms, authenticated
  heartbeat identity, override rejection, independent remote authority, bounded
  local release tombstones, restart/replay safety, legacy-shadow wake completion,
  idempotent acknowledgement retry, and uninstall refusal with remote authority.
- `DaemonServiceIntegrationTests`: corrupt local archive retains independent remote
  authority and reports degraded transport without overwriting evidence; failed
  persistence never acknowledges or applies a new arm. Uses temporary files and
  injected effects, never a daemon process or machine shutdown.
- `PrivilegedHelperManagerTests/failedWakeCompletionRequiresRetry`: failed RPC
  returns an explicit negative acknowledgement and preserves visible failure state.
- `ThemeConsistencyTests/settingsSectionsDoNotNestDecorativeCards`: newer main
  panels share native Settings forms. The existing literal-color guard now also
  rejects view-level named hue overrides; numerical contrast checks cover their
  shared roles in both appearances.
- `scripts/xcode-package-layout.test.mjs`: single Xcode package graph, isolated
  helper Mach services, existing format paths, and remote package/UI/Release gates.
- `MarketingCaptureTests/testCaptureSettingsMatrix`: Connections capture also
  asserts account panel presence. Interaction tests route to Connections and open
  destination details before operating browser controls.
- Existing enforcement, protected-work, emergency-release, remote-command,
  account/recovery, schedule, budget and persistence suites remain required.
  Local `build-for-testing` compiles their targets without executing the app host;
  remote CI runs actual hosted suites and captures. Numerical/source checks and
  successful compilation alone do not establish visual or system acceptance.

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

Remote interaction checks run before the longer capture matrix. Disclosure navigation measures its actual position and scrolls within the pane until visible, accommodating native wheel direction rather than assuming a fixed offset.

Full-resolution Today review found washed-out schedule labels over the bright sky/page fade. The hero now uses the shared atmospheric text scrim and supporting-text role, backed by the same contrast-tested surface as reflection/override inputs. `todayHeroPalette` was observed failing first; the existing white-backdrop checks establish at least 4.5:1 for both text roles. Recapture Today in both appearances and window sizes.

The shared sky text scrim also protects lockout status and recovery controls. Faint per-view text-opacity variants were replaced with the shared supporting-text role, including shutdown failure, cooldown, validation, and exhausted-budget messages. `lockoutAtmosphericPalette` was observed failing before implementation. This changes presentation only, with no enforcement or exception-policy change.

Remote browser interaction recording showed the destination disclosure inheriting its section identifier and not opening under automation. It now has a unique accessibility target and explicit transient expansion binding. `browserDisclosureAccessibility` was observed failing first; the interaction test verifies the actual mapping removal control appears and exercises removal. No stored setting or browser enforcement rule changes.

The browser disclosure uses the same labeled button pattern as Manual setup: the entire row opens it, it participates in keyboard navigation, and VoiceOver receives Expanded/Collapsed. This avoids native Form chevron-only hit areas. The source regression was observed failing for the button action and accessibility value before implementation.

The remote AX lookup demonstrated section-level identifier propagation overriding browser child identifiers. The retained panel identifier now belongs to its heading, leaving the disclosure, enforcement switch, and break action individually addressable. The regression checks require this header scope; remote interaction remains the acceptance gate.

### Contradictory UI state review

- `PresentationStateTests`: Today off/locked wiring, setup action routing,
  completed-setup dismissal, shared helper failure copy. Four source-wiring
  regressions were observed failing before implementation.
- `ConsentPresentationTests`: configured extension duration, unavailable extension,
  schedule times and overnight unlock, weakening delay, day off, malformed JSON
  and times, and unavailable legacy override. Tests preceded the new pure preview
  type; the first run failed because that type did not yet exist.
- `EnforcementHealthTests`: health resolution remains covered; updated copy and
  remediation expectations were observed failing before the changes. Warnings
  describe readiness failures without implying Curfew is currently locking.
- `scripts/test-theme-background.sh` includes these pure checks without an app
  host, windows, permission requests, or enforcement effects.
- Remote capture assertions use the revised helper and keyboard failure copy.
  Visual acceptance and real signed-helper verification remain separate gates.
- `TaskBrowserEnforcementViewModelTests`: existing freshness/setup regressions now
  run hostlessly; added stale-extension repair and off-preference summary checks.
  `PresentationStateTests/browserCopy` failed before the panel changes. A missing
  summary API failed before its implementation. The view model moved intact to a
  separate pure file so background tests do not instantiate browser services.
- `ConsentPresentationTests/pendingReplacement`: same-schedule cancellation and
  changed-schedule replacement disclose pending edits lost on another weekday.
- `PresentationStateTests/canonicalSync`: enrolled account hides inactive legacy
  service rows; observed failing before the visibility correction.
- `CalendarPresentationTests`: injected denied/restricted/not-determined/write-only
  access replaces stale full-access status without constructing an event store;
  extension advice matches eligibility. Tests preceded the new injection/copy APIs.
- Consent content scrolls independently of decision buttons so long assistant
  reasons cannot push Deny/Approve offscreen; unavailable requests say so directly.
- `MarketingCaptureTests/testCaptureAStateConsistency`: actual-window assertions for
  off/locked Today, completed setup with and without Accessibility, and malformed
  consent with disabled Approve. Runs only on the isolated runner, in light/dark
  at both sizes. `PresentationStateTests/stateFixtures` failed before fixture wiring.
- `PresentationStateTests/shutdownCopy` failed before removing shutdown build jargon;
  `ShutdownPanelStateTests` retains availability and essential Automation consent checks.
- `configure-ci-display.test.mjs`: select an advertised mode fitting default windows,
  reject insufficient display modes, and refuse execution outside isolated CI.
  The first run failed before the script existed. No local display changes occur.
- `PresentationStateTests/uncroppedCapture`: observed failing before comparing actual
  screenshot dimensions to the asserted window frame. Previously clipped default
  images do not prove layout acceptance, even if their screenshot suite passed.

### Account readiness consistency after main integration

`DaemonRegistrationRepairTests` exercises the actual replacement workflow with
isolated OS-operation boundaries: `orderedRepair`, `admissionFailure`,
`registrationFailure`, and `authenticationFailure`. All four failed before the
workflow was implemented and passed afterward. These do not register a real
helper, inspect protected state, sign in, or control the desktop; signed-app
wiring and live acceptance remain required.

Review regressions: `cancellationDuringRemoval` and
`cancellationDuringVerification` failed before adding cancellation fences;
`concurrentRepairIsRejected` covers overlapping entry. Final producer activation
is a synchronous, nonthrowing MainActor commit. `DaemonMaintenanceAdmissionTests`
validates expired remote state, both local deadline files, malformed control
state, device mismatch, and active authenticated/legacy control formats.
`mixedControlFormatBlocks` observed the malformed authenticated-to-legacy
downgrade before shape discrimination fixed it. These tests use isolated data;
file ownership, authorized bounded reads, producer quiescence, and installed
SMAppService replacement still require their app-boundary implementation.

Installed-runtime acceptance on 2026-10-12 remains incomplete despite passing
native CI `38315375674`: the signed StudioDev update is installed, but launchd
retains a legacy helper registration without the authenticated XPC endpoint.
The current Codex OAuth reconnect failed in Chrome and the hidden in-app browser;
staging logs identify D1 write-quota errors in authorization and token refresh.
Ordinary sign-in loads, so browser extension attribution remains unproven.
Existing fixture/hostless coverage does not exercise that migration
or prove real connector authentication. See `remote-mcp-acceptance.md`; no
additional lock/unlock or local UI test was run for this documentation correction.

Remote locks require both a fresh daemon heartbeat and an authenticated ready connection, while Studio Dev still yields to a live higher-priority Curfew owner. Settings refreshes signed status on opening, activation, and the existing heartbeat interval. Pending approval opens the macOS approval pane; installed connection failures route to General; installation is offered only when needed. Account messages describe an unchanged schedule instead of claiming protection is active.

Signed Studio Dev launch policy: `StudioDevLaunchBehaviorTests` checks that its
Debug-compiled app arms without an opt-in variable, ignores spoofed test-host
environment markers, and rejects the demo fixture; personal Debug cannot spoof
Studio Dev through `CURFEW_FLAVOR`. The existing Debug and Release tests retain
their respective policies. The assertions failed at compile time before the
bundle-bound policy parameter existed. `CurfewApp` passes its actual bundle ID,
and `RuntimeEnvironment.testHostDecision` requires a loaded XCTest runtime for
both signed Studio Dev and Release even when test environment markers are
present. The installed signed launch audit records `enforcementArmed: true`
and active health. A separately authorized Codex Staging lock subsequently
produced an applied receipt, a live locked report, the installed app's
`lockout.started` event, and a full-screen enforcement window; the report,
audit stream, and window all returned to working/absent at the deadline. This
is manual installed-runtime acceptance, separate from automated coverage and
from the still-unverified Claude-phone and remote-unlock journeys. See
`remote-mcp-acceptance.md`; no further control command is authorized.

Local status truthfulness remains open: the verified remote lock exposed that
`curfew-ctl status` and local MCP's `curfew_status` / `curfew_get_time_remaining`
derive a schedule prediction instead of observing the app/daemon. A future
regression must exercise the actual CLI and MCP outputs with controlled fresh,
stale, remote-lock, release, disarmed, and cross-flavor observations. The
current native and MCP suites do not cover that claim; do not count the
coordinator's correct status report as coverage of these local readers.

Hostless coverage: `PrivilegedHelperManagerTests.remoteReadinessRequiresAuthenticatedConnection` rejects unavailable, unauthorized, stale, and failed registration despite a fresh heartbeat file. `PresentationStateTests` checks recovery routing and copy. The new assertions failed before the fix; CI retains full app behavior and screenshot checks. No local UI execution or app launch. This changes readiness presentation and recovery routing, not enforcement rules, persisted identifiers, or the wire format. Rollback is the readiness/copy change; signed helper and real macOS approval verification remain separate.

Account consistency captures add `account-offline`, `account-sign-in-required`, and `account-helper-unavailable` in both appearances and sizes. They use an explicitly injected no-op account transport; the helper rejection is synthetic. Assertions require the matching status and repair action before window capture. No account sign-in, Keychain, network enrollment, or helper registration occurs.

Account rejection copy now distinguishes expired sign-in, explicit server access denial, and local remote-update failures. A version without background protection explains availability without directing to a hidden General section. `AccountStatusPresentationTests` exercises actual status-to-copy resolution in the hostless suite; both regressions failed before correction. The existing sync status enum is extracted unchanged for hostless coverage, with no identifier or wire changes.

Final recovery-copy review: Today’s off state describes following the local schedule without promising that independent remote controls cannot lock the Mac. Uninstall failure uses the product action as its heading, with specific diagnostics retained. Unavailable remote locks offer Get Curfew using the shared production website origin rather than a duplicated URL. `PresentationStateTests.offAndRecoveryCopy` failed first; the unavailable-feature screenshot asserts its website action. Enforcement, uninstall order, and account behavior are unchanged.

| Menu-bar contrast and setup state | `ThemeConsistencyTests.menuBarContrastAndAccess`, `CurfewUITests.testMenuBarPopoverOpensActualView` | Hostless regression fails first; remote interaction opens the real status item. |
| Menu-bar visual state coverage | `MarketingCaptureTests.testCaptureMenuBar` | Ready, permission missing, keyboard interrupted, verification failure; both appearances; fixed-width popover and complete screenshot geometry asserted. |

| Off plus scheduled warning | `PresentationStateTests.menuOffExtension`, `CurfewUITests.testOffMenuDoesNotOfferAnExtensionDuringScheduledWarning`, `MarketingCaptureTests.testCaptureMenuBar` | Menu hides the grant action while disarmed, even when the schedule offers it; both appearances captured remotely. |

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

The preflight uses nine independent XCTest methods, one per state family. A failure
in one state does not prevent the other families from being exercised; each still
asserts its own screen and state before attaching an image.

AI weekly allowance: `AuditGrantWiringTests.exhaustedAIExtensionIsNotGranted`
exercises actual manual and automatic model approval with an exhausted tracker.
Both regression cases failed before implementation on remote run 38114876113.
`availableAIExtensionConsumesAllowance` covers the successful path. The pure
`ConsentPresentationTests.exhaustedExtension` and source binding/fixture check
cover the disabled action and reason. Ten preflight families include an actual
exhausted consent sheet in four appearance/size combinations. No local app launch.

Website identity: `landing/tests/unit/design.test.mjs` verifies the shared
design source, user-facing product proposition, real navigation pages, and
absence of the standalone MCP fixture. `scripts/landing-contract.test.mjs`
preserves account navigation and legal policy assertions. The Astro build and
`landing/tests/acceptance/site.spec.mjs` cover rendered routes, keyboard
navigation, and imagery in Chromium, Firefox, and WebKit. Manual phone/desktop
light/dark captures cover layout and overflow. No native app or account
backend behavior changes; rollback by restoring the previous website commit.

Guide routing: `landing/tests/unit/design.test.mjs` maps prominent guide
links to navigation entries in `web/docs/docs.json`; its new assertion failed
before the link correction. `landing/tests/acceptance/site.spec.mjs` checks
the published Guides destination and the retained HTML guide's anchors.
`pnpm --dir landing docs:check` validates the Mintlify source. Hosted checks
must confirm each published destination and the live landing links after the
Mintlify and Workers deployments. No account, native app, or wire behavior
changes; rollback restores the prior landing release and docs commit.

- Website hosting configuration: native `cf build --mode staging` and
  `cf build --mode production` must emit `DOCS_MODE=mintlify` with the reviewed
  upstream and static assets. Validate the selected production bindings through
  native `cf deploy --prebuilt --mode production --dry-run --provision=false`
  before requesting cutover approval. Existing
  `landing/tests/unit/site-worker.test.mjs` covers proxy routing and credential
  isolation; `landing/tests/acceptance/site.spec.mjs` uses the explicit local HTML
  guide mode through the same native hosting configuration.
- Workers asset safety: static artifact sealing rejects `_worker.js` and
  `_routes.json`; `.assetsignore` also excludes them from Static Assets.
  Validate ordinary native staging/production build and prebuilt dry-run output.
  Signed native activation selects the verified prepared directory through the
  existing production `assetsDirectory` setting rather than rebuilding Astro.
- Account navigation: hosted marketing `/account` must return a noncached 302
  to the existing staging portal. Account subpaths, query-bearing callbacks,
  POST bodies and Authorization-bearing requests must not use this handoff.
  `landing/tests/unit/site-worker.test.mjs` verifies that overlapping site and
  portal host configuration returns a noncached 503 without a redirect loop.
  Accept the destination's actual sign-in delivery separately; the marketing
  Worker does not own account sessions or API behavior.

## 19. User-facing documentation and launch acceptance

- `Public help covers setup, daily use, Plus, integrations, and recovery while retaining existing routes.`
  - `scripts/user-docs.test.mjs` — navigation journeys, unique routes, front matter,
    local page links, and removal of issuer API references.
- `Activation and purchase recovery describe the actual About panel and confirmation-page delivery.`
  - `scripts/user-docs.test.mjs` — activation route, receipt distinction, and no
    unsupported payment-success claims after failed key delivery.
- `Assistant help explains provider processing; upcoming Plus guides do not imply current availability.`
  - `scripts/user-docs.test.mjs` — provider disclosure and launch availability notes.
- `Help accurately explains local-read disconnection, legacy override rejection, saved-schedule countdowns, and older-entry export before uninstall.`
  - `scripts/user-docs.test.mjs` — four reviewer-found regressions, each observed
    failing before correcting the guide; documentation tests also run in CI.
- `Public help avoids self-narrating editorial phrases and unnecessary contrast.`
  - `scripts/user-docs.test.mjs` — observed failure for the old guide prose and
    purchase-confirmation narration before the copy audit. Existing factual
    checks retain availability, disconnection, export, and enforcement limits.
- `Mintlify renders the help with working navigation, anchors, and external links.`
  - `mint validate` and `mint broken-links --check-anchors --check-external`
  - Desktop/narrow, light/dark, and keyboard inspection of `mint dev` (manual).
- `Launch instructions match signed app, purchase/provider, and actual hosted behavior.`
  - `Documentation/user-docs-launch.md` — exact-artifact/operator acceptance;
    intentionally pending until observed, not inferred from documentation tests.

## Legal page readability

- `Current legal pages group title, introduction, dates, and update navigation.`
  - `landing/tests/unit/legal.test.mjs` checks one publication date and grouped metadata.
  - `landing/tests/acceptance/site.spec.mjs` checks metadata and history navigation in the rendered pages.
- `Archived privacy tables retain column context in their stacked narrow layout.`
  - `landing/tests/unit/legal.test.mjs` verifies labels are derived from retained table headings.
  - `landing/tests/acceptance/site.spec.mjs` checks visible mobile labels and overflow.
- These changes affect website presentation only. Policy source archives, native app,
  enforcement, billing, and providers are unchanged. Rollback restores the prior
  landing build; publication requires the normal website release checks.

## Domain migration

- Owner-only maintenance: backend policy/owner/auth/admission/recovery/passkey/billing/socket suites cover strict deployment binding, normal Apple/authenticator/recovery/Google onboarding, credential isolation, single-use DPoP, bounded bodies, private commit deadlines and actual Durable Object hibernation/alarms. Backend operator tests cover exclusive private input files, phase/environment mismatch, checkpoint/fence ordering, no repeated revocation, audit isolation, staging credential retention and cf database identity/schema/migration checks. Actual provider, signed native and physical-device journeys remain live gates.

| Behavior                                                            | Automated coverage                                                 | Live acceptance                                       |
| ------------------------------------------------------------------- | ------------------------------------------------------------------ | ----------------------------------------------------- |
| Derived URLs, invalid origin rejection, immutable artifact identity | `scripts/deployment-config.test.mjs`                               | Same artifact/hash in native and backend release      |
| New native endpoints and authorization-only migration               | `DeploymentEndpointTests`; `AccountOAuthEnrollmentTests`           | Same Mac reconnects and reads retained encrypted data |
| Safe public redirect and API retirement                             | `landing/tests/unit/domain-routing.test.mjs`; license domain tests | DNS/TLS and old/new host requests                     |
| Recovery gate, transactional revocation and idempotency             | curfew-sync `domain-migration.test.ts`, `service-config.test.ts`   | Provider-ready maintenance cutover and drained fences |

- Release endpoint provenance: `scripts/release-configuration.test.mjs` covers configured and alternate domains, changed manifests, source revisions, and signing keys; `scripts/release-candidate.test.mjs` binds native configuration and candidate signatures to the shared deployment identity.
- Operator documentation follows the existing canonical account fallback tests
  in `landing/tests/unit/site-worker.test.mjs` and hosted/local admission tests in
  `scripts/publication.test.mjs` and `scripts/local-release.test.mjs`. These cover
  fail-closed routing and source/provenance admission; actual deployment,
  staging/device acceptance and post-cutover monitoring remain separate checks.
- Provider administration: use approved native CLI access outside PR validation. `scripts/deployment-config.test.mjs` prevents the website workflow from receiving production Cloudflare deployment credentials; provider inventory remains access evidence, not release acceptance.

- Domain migration operator sequence: backend `scripts/production-audit.test.mjs` verifies readiness before production mutations; `scripts/cutover-readiness.test.mjs` covers receipt completeness, identity and freshness. Email sender activation additionally requires Cloudflare DNS verification and live delivery acceptance.

- Public policy announcement: browser acceptance covers separate header, notice, and hero bounds at 1920, 390, and 320px; current-policy checks preserve rights and exclude internal implementation inventories. The home regression also checks that the stylesheet URL matches the current CSS content.

## Private web build cache

- `scripts/turbo-cache.test.mjs` verifies the Studio endpoint, Curfew namespace,
  signed artifacts, uncached deploy/development tasks, native Turbo invocation,
  pinned shared authentication action and trusted-main credential boundary.
- `pnpm --dir web typecheck` checks both web packages; CI runs the same task after
  short-lived workload-identity authentication. An authenticated two-run Turbo
  HIT remains the live acceptance check; source assertions alone do not prove it.
- This affects development checks only. The native app, release signing, license
  behavior, Astro frontend and Mintlify publishing remain independently managed.
  Removing remote authentication returns CI to its existing local-only cache.

## 20. Plus activation and purchase restoration

- `CalendarMonitorTests` isolates activation syncs via an injected `NotificationCenter` while posting `NSApplication.didBecomeActiveNotification` on `NotificationCenter.default` in `oldReplyCannotResumeRestartedSession`, ensuring stale permission replies and shared test-host activations cannot trigger unexpected calendar reads.
- `Subscription expiry publishes eligibility and reconciles Plus modules without a key mutation.`
  - `LicenseExpiryTests`: real signed keys with an injected local clock verify
    the exact deadline, observable state, one callback, unchanged persisted
    purchase, lifetime/new-subscription replacement, cancellation, matching
    renewal, same-key API reevaluation and failed incoming-key boundaries.
  - `LifecycleWiringTests/expiryBoundaryStopsModules`: display, armed and wake
    entrypoints close eligibility and stop an injected Calendar source. These
    model integration cases run in the isolated native suite.
  - Typed activation notices lose success when that purchase expires or is
    replaced; expiry preserves in-flight restore work, sent confirmation and
    user errors. `LicenseExpiryTests` exercises those transitions.
  - Existing cryptographic, stale-renewal and free-schedule tests remain required.
    Signed installation must separately observe real paid expiry, background
    status, return from sleep and restoration without changing system time.
    Reverting this change restores delayed eligibility updates; it does not
    migrate persisted licenses or change their signature/issuer contract.

- `A paid checkout opens Curfew in one click and persists a verified license.`
  - `web/worker/test/purchase-flow.test.ts`: paid/unpaid webhook boundary,
    activation ticket exchange/redemption, expiration, no-store responses.
  - `LicenseActivationTests`: real Ed25519 verification, offline reload,
    rejection of forged/expired keys, strict build-specific URL parsing, and
    repeated-callback race (observed failing before the fix).
  - `landing/tests/acceptance/site.spec.mjs`: primary activation link, manual
    fallback, delayed delivery, unavailable service, and retry entry point.
- `Restoration proves purchase-inbox ownership without requiring an account.`
  - Issuer tests: identical unknown/known inbox responses, delivery link without
    a license, latest subscription refresh, rate-limit/invalid-email failures,
    missing email setup, and signed legacy-event index repair.
    Review regressions cover unrelated-product rejection, actual signed renewal
    followed by cancellation, and old `curfew-pro` lifetime keys without `plan`.
    Additional failing-first cases cover metadata-free checkout backfill, prior
    cancellation repair, Unicode inboxes, and a deliberately delayed older
    invoice completing after a newer one. All 16 issuer tests pass.
  - Browser tests: email form, sent state, activation link from fragment,
    fragment removal and same-document navigation.
  - `LicenseActivationTests/requestsRestoration`: sending a link does not grant Plus.
  - `LicenseActivationTests`: failed silent refresh, stale refresh after a newer
    activation (including the same subscription), and canceled restore completion
    while a subsequent request remains suspended.
    `cancelsQueuedActivation` verifies cancellation before task execution sends
    no redemption request and leaves no progress/error state.
    `isolatesIssuerEnvironments` checks production/development URL selection and
    that activation and renewal use the same build-specific issuer.
    `isolatesIssuerSigningKeys` checks fixed production/development signer pins.
    `productionLicenseTrustIgnoresEnvironmentOverrides` checks production bundle
    selection despite the generic flavor resolver accepting a development
    override, plus the isolated development/Studio Dev bundle identities.
  - `scripts/license-worker.test.mjs`: opt-in recovery configuration fails closed
    with missing settings and renders a sender allowlist plus two rate limits.
  - `CurfewUITests/testPurchaseRestoreAndManualActivationAreReachable`: native
    restore sheet, empty-field validation, cancellation, and manual-key fallback.
    CI at `3f12cda` failed to expand the disclosure; the replacement test uses
    the accessible manual-entry button and checks that its field appears.
    The later recording shows Expanded with an unnamed field; the fix adds an
    explicit label/identifier and checks both expansion and identified input.
    The hosted interaction passed at `8399b8a4` in 12.392 seconds.
- `The purchase preview has its own host without changing coordinator routes.`
  - `landing/tests/unit/site-worker.test.mjs`: observed the absent staging route
    first, then verifies the dedicated hostname, disabled workers.dev/previews,
    and unchanged production routes.
- `The issuer exposes its public verification identity without secret material.`
  - `web/worker/test/purchase-flow.test.ts`: exact public-only health response,
    issued-envelope verification against that key, and generic 503 for a bad
    signer. Both assertions failed first; all 18 issuer tests pass.
- `Actual provider and installed-app behavior matches the new path.`
  - `Documentation/plus-activation.md`: provider/signer pairing, test checkout,
    actual sandbox checkout, matching public signer and authenticated restore
    inbox delivery, actual native Debug checkout/restoration, cold opening and
    retained entitlement after a fresh process launch are recorded. Owner-clicked
    signed candidate activation and retained entitlement also pass. The signed
    native restore form delivered its real email, and the owner-clicked handoff
    shows active, verified lifetime access in that candidate. Production
    distribution remains pending.
  - Authenticated Apple account and downloaded public-certificate metadata
    establish Studio team `T95VDD3A4W`, its existing signing certificate and
    notarization key ID. GitHub secret metadata confirms the verified issuer is
    configured. These checks establish setup metadata, not signing or notarization
    success; private-file provisioning and team alignment remain unfinished.
  - The approved CI certificate matches its generated key; `notarytool history`
    authenticates with the new dedicated key. GitHub secret metadata confirms all
    six Apple inputs are configured. Artifact notarization remains unverified.
- `Release signing matches the verified Studio account.`
  - `scripts/release-entitlements.test.mjs`: app, widget and artifact-verifier
    identity must match `T95VDD3A4W`; the regression failed before the correction
    and passes afterward. The twelve release-policy tests pass.
- `Lifecycle reconciliation tests use an isolated license store.`
  - `LifecycleWiringTests/licenseActivationReconciles()`: observed failing with
    the real retained sandbox purchase before injecting the helper's per-test
    defaults into its license gate. The original free-to-Plus assertions remain.
- `The release embeds the public half of its retained updater signing key.`
  - `scripts/sparkle-public-key.test.mjs`: published RFC 8032 seed/public-key
    vector, malformed/missing inputs, and absence of private material in output.
    All four cases failed before the helper existed and pass afterward.
  - `scripts/release-entitlements.test.mjs`: derived key reaches the archive and
    appcast signing precedes DMG publication; both workflow regressions failed
    before their corrections. All 57 repository script tests pass.
  - A signature from the installed pinned Sparkle `sign_update` binary verifies
    with the derived fixture public key. No production secret was retrieved;
    execution with the retained GitHub secret and the signed artifact is pending.
- `Stripe staging and production are explicitly isolated.`
  - `web/worker/test/purchase-flow.test.ts`: nine guard regressions failed first;
    live/test mismatches, malformed/missing event flags, invalid/missing runtime
    configuration and wrong-mode replay are rejected before KV access. A valid
    live fixture is accepted only with explicit live configuration. All 28 issuer
    tests and TypeScript checks pass locally.
  - `scripts/license-worker.test.mjs`: six rendering regressions failed first;
    required live/test values reach runtime bindings, and missing/invalid or
    hostname-mismatched selections cannot produce a deployment config. All 61
    repository script tests pass. Generated Wrangler bindings include the mode.
  - Provider audit: only the account's shared Test mode environment exists.
    A separate general sandbox provides full settings isolation, but is optional
    for the existing checkout/restore integration. Keep shared settings untouched
    and use test-only payment objects and the staging webhook. The owner
    stopped live Stripe mutations and production purchase-service rollout;
    `Documentation/plus-activation.md` records the two prior live metadata edits.
    Guard source is pushed at `e6fc60c9` with a successful staging Worker Build;
    deployed runtime mode and provider purchase acceptance remain unverified.
  - `web/worker/test/purchase-flow.test.ts`: ten health mode/signer combinations
    failed first and pass with allowlisted `test`/`live` output and sanitized
    `unconfigured` for missing/invalid bindings. Exact response keys, no-store,
    unchanged signer HTTP status and absence of KV/email side effects are covered.
    The diagnostic is local pending review/push; it does not certify payment flow.

## Plus activation deployment integration

- `LicenseActivationTests` covers issuer selection, independent signer trust,
  activation persistence, invalid callbacks, and restoration/renewal races.
- `scripts/license-worker.test.mjs` exercises the approved production domain with
  live payment mode and rejects incompatible host/mode configuration.
- `web/worker/test/deployment.node.mjs` checks generated native configuration,
  restricted recovery email, matching portal, environment-specific rate limits,
  explicit live/test modes, and refusal of production resources in staging.
- `web/worker/test/domain.test.ts` covers deployment identity headers and retired
  hosts; purchase-flow tests cover sanitized signer/mode health and purchase paths.
- `landing/tests/unit/purchase-profile.test.mjs` exercises production, staging,
  and local issuer/scheme pairs and rejects unknown deployment modes.
- Website checks and purchase browser scenarios cover the generated issuer,
  one-click callback, manual fallback, retry, and inbox restoration.
- Signed candidate and actual hosted purchase/restoration remain release checks;
  local mock responses and unsigned compilation cannot satisfy them.

- `scripts/website-artifact.test.mjs` rejects production purchase settings in a
  staging artifact, staging stamps in production publication, and incorrect
  restoration schemes, including retired Studio Dev callbacks on either or both
  staging purchase pages. Website CI runs browser acceptance for both retained modes.
- Recovery-renderer regressions accept the current production portal and reject
  issuer/portal environment mismatches; local profile tests use the native
  development app's staging issuer.
- `scripts/website-deploy.test.mjs` executes each operator command with an inherited
  opposite mode and mismatched page output. Correct builds retain their requested
  mode and package the verified directory despite an inherited asset override;
  mismatches stop before any provider command.
- Deployment configuration tests preserve account/passkey identity and reject
  insecure or cross-environment origins. `DeploymentEndpointTests` and the recovery
  renderer tests require purchases and account entry on the canonical staging
  website. Site Worker tests preserve callback bodies, authorization, session
  cookies and backend errors through the staging-only account binding; website
  assets use a separate path and old public purchase links redirect without
  forwarding authenticated writes. Browser acceptance checks the modern shell
  and the checkout/restore states in each supported browser.
- `DeploymentEndpointTests` keeps staging purchase and account entry on one
  website and preserves the production destination. Setup command
  tests review the checkout website and reject test credentials before
  any provider command using disposable local fixtures.

- Provisioning validation reads Apple’s ApplicationIdentifierPrefix and accepts
  its literal wildcard-string domain authorization
  while the signed app retains its exact account-domain entitlements.
- `scripts/release-entitlements.test.mjs` requires Hardened Runtime in the app
  and widget Release configurations. The signed candidate still requires Apple
  notarization acceptance; build-setting checks do not establish that outcome.
- Signed entitlement comparison resolves only the approved Studio Keychain
  prefix, validates signing-derived identity fields, and rejects added, missing,
  or changed capabilities. Read-only file selection remains explicitly declared;
  the comparison does not discard unexpected permissions to accept an artifact.

### Development app consolidation

| Behavior                                                                                                                                      | Coverage                                                                                             |
| --------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Only Curfew and Curfew Dev are built; app/widget IDs and install paths stay distinct                                                          | `scripts/dev-consolidation.test.mjs`; signed Debug/Release builds                                    |
| Development preferences, shared history, account and Docket credential services stay in the installed store                                   | `CurfewFlavorTests.derivedValues`; `AppNamespaceTests`; `scripts/dev-consolidation.test.mjs`         |
| Canonical and predecessor development identities resolve consistently for embedded helpers                                                    | `CurfewFlavorTests`; `AppNamespaceTests.studioIdentityWins`                                          |
| A development app cannot inherit production enforcement priority                                                                              | `AppNamespaceTests.ownershipSurvivesTheRename`; `DevelopmentDaemonSafetyTests`                       |
| Signed Dev arms normally, cannot enter demo fixtures, and disarms only in a real test host                                                    | `DevelopmentLaunchBehaviorTests`; isolated CI captures exercise unsigned demo fixtures               |
| A unit-test host stays out of the Dock and the menu bar and opens no windows, so concurrent test runs do not look like extra copies of Curfew | `DevelopmentLaunchBehaviorTests`; `DestinationSnapshotTests` still render under the accessory policy |
| A capture fixture asked to stay behind never brings itself forward, and nothing else can ask                                                  | `DevelopmentLaunchBehaviorTests/captureCanStayBehind()`                                              |
| Uninstall targets Curfew Dev and its retained store without removing production or dormant personal-development state                         | `UninstallCoordinatorTests`                                                                          |

The installed upgrade additionally requires readback of schedule, history,
account connectivity, authenticated helper readiness, and ordinary update trust.
Do not run lockout/shutdown acceptance or UI suites on the operator desktop.

| Protection discovery and visible background-protection removal | `scripts/protection-settings.test.mjs`; `CurfewUITests.testGeneralKeepsNavigationAndSetupInView`; signed installed Settings review |
| Protection navigation exposes its title through the native text value; demo Connections includes browser controls | `CurfewUITests.testSettingsSidebarSupportsArrowKeys`; `testManageAIAccessAlwaysOpensConnections`; `testTaskBrowserEnforcementPanelActions` on the isolated runner |
| Home leads with the product; footer policies remain keyboard accessible; Plus deep links survive delayed webfonts | `landing/tests/acceptance/site.spec.mjs` in Chromium, Firefox and WebKit |
| Purchase pages use the matching production or canonical Dev activation scheme | `landing/tests/unit/purchase-profile.test.mjs`; staging and production browser acceptance; Astro typecheck and shared TypeScript lint |
| Static builds contain namespaced website styles, scripts and fonts; retired staging links cannot redirect to another host | `landing/tests/acceptance/site.spec.mjs` asset delivery; `landing/tests/unit/site-worker.test.mjs` double-slash redirect regression |
| Consolidated staging keeps website and account navigation on its canonical host; old emailed links retain their fragments | Hosted modern homepage, account security-check navigation, actual restore email and compatibility redirect review; native signed-upgrade activation check |

| Incremental signed builds refresh embedded helpers/plists; Dev uses its canonical service | `scripts/dev-consolidation.test.mjs`; `DaemonPlistTests`; `AppNamespaceTests`; signed helper reconnect |

### Public Plus help

| Behavior                                                                                                                                                                            | Coverage                                                                                                                                                                 |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Licensing help covers app activation, email restoration, manual fallback and offline access without advertising planned features as available                                       | `scripts/user-docs.test.mjs`; Mintlify validation and hosted licensing-page review                                                                                       |
| Release help requires the official app, links to canonical download and restore pages, and excludes draft assets and private checkout links                                         | `scripts/user-docs.test.mjs`; Mintlify validation and external/anchor checks; read-only hosted link verification                                                         |
| Installation help retains macOS requirements and the deployment manifest's canonical download link; the download page owns current installer availability and Plus remains separate | `scripts/user-docs.test.mjs` platform/download and planned-Plus checks; manual availability-copy review; Mintlify validation and approved first-party guide verification |

`web/worker/test/deployment.node.mjs` verifies that native recovery-email bindings
derive the sender and sole allowed address from the selected artifact. It covers
changed artifact addresses and the exact canonical production/staging senders,
while retaining Stripe-mode, portal, resource, and rate-limit separation checks.
Local issuer tests and both-mode cf build/prebuilt dry-runs cover configuration
packaging; delivery and provider authorization remain deployment acceptance.

Docs publish independently of app and payment-service rollout. Revert this docs-only change to restore the prior instructions; no account or purchase data changes.

### Explicit local-build publication

| Requirement                                                                                                                                                                                    | Evidence                                                                                                                              |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| Local candidates identify their evidence and never borrow a hosted workflow run                                                                                                                | `scripts/release-candidate.test.mjs`                                                                                                  |
| Missing, failed, skipped, substituted, stale or mismatched test/signing evidence prevents admission                                                                                            | `scripts/local-release.test.mjs`; retained log digest verification                                                                    |
| A later publication commit must be clean, descend from the signed source and preserve native source and dependencies; the mounted-app verifier must run from the exact clean original checkout | `scripts/local-release.test.mjs` with disposable real Git history, dirty-checkout and committed entitlement-policy mutation rejection |
| Exact DMG bytes pass ticket verification and the full mounted-app verifier; rejection still unmounts the image                                                                                 | `scripts/local-release.test.mjs` tests the OS adapter; actual macOS execution on retained release bytes remains required              |
| Local publication preserves all existing acceptance and staging gates, checks the current publication head and retains the original signed-source tag                                          | `scripts/publication.test.mjs`; actual private owner/staging acceptance                                                               |

The regular release-policy gate runs these script tests. Local evidence and
owner receipts remain private. Neither unit fixtures nor a local candidate
record establishes interactive device, staging, or production acceptance.

### Installer availability at publication

`scripts/publication.test.mjs` verifies activation-only homepage and download
copy, the exact accepted installer URL, unchanged Plus availability, immutable
retained inputs and rejection of unknown or ambiguous availability copy before
output creation. Live verification rejects stale homepage/download copy,
missing installers and downloaded bytes that differ from the signed candidate.
Rendered review covers the derived pages with the retained styles and assets;
actual public download verification remains a post-publication requirement.

Rollback restores the previous website assets and feed together; preparation
does not modify native files, enable sales or remove owner/staging gates.

### Staging product domain

| Behavior                                                                                                                                                            | Verification                                                                                                                                                                              |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Product staging hosts remain distinct from production                                                                                                               | `scripts/deployment-config.test.mjs`                                                                                                                                                      |
| Dev associations use staging while retaining the existing Keychain group                                                                                            | `scripts/deployment-config.test.mjs` generation fixture                                                                                                                                   |
| Public redirects preserve paths; credential-bearing requests stop without forwarding                                                                                | `landing/tests/unit/domain-routing.test.mjs` for both environments                                                                                                                        |
| Staging routes use the product zone and keep the old public redirect route                                                                                          | `landing/tests/unit/site-worker.test.mjs`                                                                                                                                                 |
| License recovery sender and portal match the selected environment                                                                                                   | `scripts/license-worker.test.mjs`                                                                                                                                                         |
| Local license tooling follows manifest sender and purchase-origin changes while retaining test mode and local storage                                               | `scripts/deployment-config.test.mjs` local parity and alternate-manifest generation fixture; generated-file CI check                                                                      |
| Current-domain reconnect, recovery and storage failures retain their existing authorization safeguards                                                              | `AccountEnrollmentReauthorizationTests`; `AccountEnrollmentRecoveryTests`; `AccountEnrollmentStorageRecoveryTests`; `AccountEnrollmentCompletionTests`; `NativeAccountSyncTransportTests` |
| Old-domain or unmarked grants require fresh authorization while retaining the same Mac, owner and encryption keys; rejection or cancellation keeps sign-in required | `AccountEnrollmentReauthorizationTests.domainMigrationRetainsSavedMac`; `unsuccessfulDomainReconnectStillRequiresSignIn`                                                                  |
| Reconnect does not report readiness if saving its checkpoint fails, and permits retry after storage recovers                                                        | `AccountEnrollmentReauthorizationTests.failedReconnectCheckpointRetainsSignInRequirement`                                                                                                 |
| Retained account/device data, new-host passkeys, provider callbacks, native reconnection, and Sandbox restore                                                       | Actual protected staging walkthrough and private release acceptance                                                                                                                       |

Production promotion uses the protected resume phase and retained accepted artifacts; see [production-domain-promotion.md](production-domain-promotion.md). Source checks and a configuration flag do not replace its runtime acceptance gates.

### Account help

Account-management help is checked against the account panel's control labels
and deletion, recovery and export behavior. `scripts/user-docs.test.mjs` checks
the guide's metadata and links. A published-guide review and the authenticated
account walkthrough remain separate acceptance checks.

### Documentation branding

`scripts/user-docs.test.mjs` requires the homepage body/display font roles,
separate provider font roles, hosted mounted asset URLs, matching light/dark color
tokens, accessible shared button contrast, locally
packaged WOFF2 assets, retained OFL
licenses, and identical product/generated font configuration. Publication
acceptance separately checks loaded fonts, computed families and rendered
light/dark layouts on the provider and first-party documentation routes.

| Spring-forward missing clock minute | `ScheduleResolutionTests/scheduleWindowResolvesSpringForwardGap` checks 02:30 resolves to 03:30; shared Sunrise schedule tests retain ordinary, repeated-clock, explicit-day-offset and elapsed-extension coverage | Full unit and package regression suites |
| Independent Sunrise status accessibility | `testRestScreenShowsWakeRequestStatus` finds the identified accessibility element across native element types and requires the exact off-state label on its own hittable element; the status does not merge with adjacent help text | Real native UI without enabling wake |

| Sandboxed app/companion exchange | `RestPresentationFilesTests` covers independent instances, bounded slots, private modes, scoped removal, missing exports and symlink rejection; `RestSandboxExchangeTests` uses separate defaults domains for host import, receipt validation, stale/forged rejection and recovery after a rejected file write | Actual native host must acknowledge two fresh publications; normal unit/CI skips are not acceptance |

| Rest handoff | `RestHandoffPolicyTests`, `RestHandoffCoordinatorTests`, `RestSaverLauncherTests`, `RestSandboxExchangeTests.fullScreenReceipt`, `CurfewUITests.testRestNowAppearsAfterReflectionAndYieldsToConfirmation` | Sixty-second eligibility, form/hold/recovery blockers, input cancellation, owned-only launcher cleanup, preview versus full-screen receipt and time/authority return barrier. Actual host transitions/authentication and final global accessibility remain native acceptance requirements. |

| Rest lifecycle recovery | `RestSaverLauncherTests.repeatWithRetainedLauncher`, `SunriseWakeCoordinatorTests.dismissalReleasesOnlyThisOccurrenceWithoutReacquiringIt`, `freshReturnTimeDismissesSunriseBeforeTheFirstResumeTick`, `helperLifecycleChangeInvalidatesAcceptanceOfAnUnchangedPlan`, `SunriseModelLifecycleTests.morningDismissalReleasesHold`, `PrivilegedHelperManagerTests.sunriseOwnershipChangesWithHelperLifecycle` | Repeated entry, post-authentication return barrier, scoped display dismissal and helper ownership generation changes; injected effects do not prove physical wake. |
| Offline companion appearance | `RestSandboxExchangeTests.corruptFilesKeepNeutralCachedAppearance`, `sharedMessageSurvivesHostRestart` | Permission failure and corrupt/missing files retain validated appearance and permitted text without reviving occurrence or receipt authority. |
| Actual full-screen companion | `RestScreenSaverHostAcceptanceTests.testSelectedCompanionEntersFullScreenAndReturnsRepeatedly` | Explicit opt-in native acceptance only. Requires an exclusively available Mac and Curfew selected through System Settings; ordinary suite skip is not acceptance. |

| Workspace region descriptions | `testRestScenesHaveReadableAccessibleControls` retains the global contrast/description audit for both real rest states; the recorded description failures establish the failing-first baseline for named workspace/navigation/destination regions. | Native hierarchy and assistive-technology focus/restoration must be verified on an isolated runner; offscreen SwiftUI hosts do not expose the complete accessibility tree. No child filtering or audit suppression. |

| Workspace accessibility and morning return | `testWorkspaceHasReadableAccessibleControlsWithoutRestCoveringIt`, `testMorningDismissalRestoresWorkspaceKeyboardNavigation` | Audit the actual unobscured shipping workspace with contrast and description checks; type into the actual morning editor, dismiss the rest host, then require visible workspace controls and arrow-key navigation to Schedule. These checks do not establish VoiceOver cursor navigation or waive the global rest audit. |

| Deterministic CI formatter | CI verifies the official SwiftFormat 0.63.1 archive checksum, reports its version and runs the unchanged full `just check` formatting gate. | The floating-version formatting failure is a toolchain failure, not a native unit or accessibility result; formatter upgrades require an intentional source migration. |

| Immediate morning return | `testMorningDismissalRestoresWorkspaceKeyboardNavigation` | The native failing-first case types into the real morning editor, skips and requires the rest host to disappear before keyboard navigation resumes. Save/skip synchronize presentation immediately; the existing restriction predicate still owns whether a rest host must remain. |

| Native workspace region names | `WorkspaceNativeRegionTests.nativeHostingContainerHasAName`, `nativeColumnsPreserveTheirChildren` | The actual offscreen native host reproduces a nil label before the bridge; existing native split columns receive names while retaining the same enabled button and updating the destination name. The real global audits remain separate. |
| Streak caption contrast | `testWorkspaceHasReadableAccessibleControlsWithoutRestCoveringIt` | The actual unobscured native failure identifies the small streak caption. Its text uses existing primary ink, while the icon retains the accent; light/dark offscreen renders do not replace native contrast acceptance. |
| Rest Screen accessibility and UI capture | `CurfewUITests/testRestScenesHaveReadableAccessibleControls`, `CurfewUITests/testRestScreenSettingsStartWithSafeLocalDefaults` | Modal rest scene audits ignore occluded background window contrast and non-app system elements (TouchBar, structural groups); UI screenshots attach via XCTAttachment without direct disk writes. |

### Retained signed installer

| Behavior                                                                            | Verification                                                                                                                                                                        |
| ----------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Only the exact retained release-tag artifact enters installation checks             | `scripts/signed-installer-acceptance.test.mjs` rejects changed origin, run, version and expired artifacts; existing candidate verification checks bytes and update signature        |
| Fresh installation exercises the Developer ID app rather than rebuilt demo fixtures | Isolated `Signed installer acceptance` workflow registers the installed app with Launch Services before `SignedInstallerAcceptanceTests`; retained subject, receipt and screenshots |
| First-run setup requires a schedule choice and actual Accessibility permission      | The signed-app walkthrough cannot advance without a choice, reaches the permission screen and verifies its blocked Next action with a usable defer option                           |
| Missing or skipped graphical execution cannot pass installation acceptance          | The workflow requires the receipt written after the real setup assertions                                                                                                           |

This lane establishes installer trust, first-launch presentation and setup gates. Background
permission approval, schedule enforcement, populated upgrades, account/provider
flows and the public updater path require their own acceptance.

### Updater release notes

| Behavior                                                                                                                                      | Verification                                                                                                         |
| --------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| Publication includes notes for the candidate version with the retained site’s navigation, fonts, and styles                                   | `scripts/publication.test.mjs` exercises the prepared output and unchanged retained input                            |
| Missing or wrong-version notes prevent output creation                                                                                        | `scripts/publication.test.mjs` rejects incomplete notes before publication writes                                    |
| Live acceptance accepts the expected same-origin hosting redirect and rejects unexpected destinations, missing or wrong-version updater notes | `scripts/publication.test.mjs` exercises customer-facing responses; actual deployed-page inspection remains required |

### GitHub Release publication

| Behavior                                                                                         | Verification                                                                     |
| ------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------- |
| A successful signed candidate for a `v0.0.x` tag publishes its release with no manual dispatch    | `scripts/publish-release.test.mjs` reads the workflow trigger and its conditions |
| The DMG, appcast, version and source commit are checked against `candidate.json` before upload   | `scripts/publish-release.test.mjs` asserts each checked field and `--verify-tag`  |
| A rerun leaves an existing release untouched, and no secret beyond the repository token is read | `scripts/publish-release.test.mjs` asserts the existence check and secret list    |
| The tag reaches shell steps only through the environment                                         | `scripts/publish-release.test.mjs` rejects inline expressions in `run` steps      |
| Release notes pages become Markdown, and unknown markup is refused                               | `scripts/publish-release.test.mjs` converts fixtures and every shipped page       |

The first live run of `publish-release.yml` is the next tag. Until then the workflow has no hosted evidence.
### Owner activation receipt

| Behavior                                                                                      | Verification                                                     |
| --------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| A draft copies the candidate, names the live predecessor, and marks every gate `pending`       | `scripts/activation-receipt.test.mjs` (draft)                    |
| A receipt cannot seal with a pending gate, blank evidence or a missing operator               | `scripts/activation-receipt.test.mjs` (unfilled and blank cases) |
| A receipt for other bytes, older than 60 minutes, or behind a moved `main` is refused         | `scripts/activation-receipt.test.mjs` (refusal cases)            |
| A valid receipt seals to the digest of its canonical JSON                                     | `scripts/activation-receipt.test.mjs` (seal)                     |
| The predecessor comes from the live Sparkle feed                                              | `scripts/activation-receipt.test.mjs` (feed)                     |

The 0.0.23 and 0.0.25 notes need no new test. The candidate preflight in `release-candidate.test.mjs` covers the version heading, and the structure in `RELEASE.md` is checked in review.

## Current-main background recovery integration

The October 23 integration includes main through `35b7587` and restores the closed-window lifecycle and recovery regressions. `BackgroundIntegrationRegressionTests` checks explicit last-window process retention. `BackgroundEnforcementTests` checks real timer-driven lockout with zero ordinary windows. Isolated CI runs the UI test because local macOS killed the unsigned runner before bootstrap. The pull request records current-main verification results. Signed background-service acceptance remains a release gate.

| Integration safety behavior                                                                      | Regression                                                                                                                                                  |
| ------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Development uninstall uses its selected bundle and leaves production and privileged state intact | `scripts/uninstall.test.mjs` executes the script inside an OS sandbox; `BackgroundServiceUninstallTests` verifies refusal preserves state and stops cleanup |
| Background acceptance never terminates apps or shuts down after settings edits                   | `DemoFixtureTests.backgroundFixtureCannotShutDown` uses a controller spy and an elapsed shutdown deadline                                                   |
| Ordinary Debug and test processes never register a supervisor                                    | `SupervisorRegistrationPolicyTests` covers release, ordinary Debug, explicit staging, test, and demo combinations                                           |

## Universal embedded executables

- The browser entrypoint filename regression runs the installed Swift compiler
  for Apple silicon and Intel in an explicit library context using the actual
  target entry filename. Reserved `main.swift` fails with `@main`; a named
  declaration file succeeds without a parser override. This isolates filename
  semantics from direct single-file `swiftc` script defaults.
- Real universal SwiftPM builds must separately compile and link the actual
  browser body, supply the appropriate library parse mode and produce both
  executable slices. Local toolchain success does not replace the hosted signed
  archive, final artifact verification or installed browser acceptance.
- The `browser-bridge` CI scope compiles only the real universal browser product
  on the hosted release toolchain. Normal full CI runs unsigned universal-tool
  packaging against actual `ARCHS`. These compiler/linking checks precede the
  separate signed archive, final artifact verifier and installed acceptance.

- `scripts/bundle-cli-tools.test.mjs` executes the Xcode bundle phase for
  universal and active-architecture builds, verifies every copied tool with
  `lipo`, preserves staging flags, and rejects each missing tool slice and a
  narrowed main executable through the final artifact packaging verifier.
- `scripts/release-entitlements.test.mjs` retains configuration, helper label,
  staging boundary, and signing assertions after extracting the bundle script.
- Real universal output for all five tools and final signed/notarized artifact
  checks remain distinct from synthetic fixtures. Installed app, permissions,
  license, updater, and populated upgrade acceptance are separate release gates.

`CurfewUITests` retains full setup-gate and assistant-access checks after current-main integration. Its four observed CI failures identify the current schedule instruction, use the native assistant checkbox, match the complete read-access explanation without XCTest's 128-character identifier limit, and verify Settings destination identifiers across repeated navigation. Permission-dependent content is tested separately by the minimum-window permission/helper cases.

| Current capture behavior                                                                               | Graphical regression                                                                                                         |
| ------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| Healthy Protection captures use an explicit ready fixture; degraded states retain their own assertions | `MarketingCaptureTests.testCaptureSettingsMatrix`, `testCaptureCriticalStateMatrix`, and `testCaptureDistinctSettingsStates` |
| Zero weekly budgets remain visible as zero in both native steppers                                     | `MarketingCaptureTests.testCaptureDistinctSettingsStates`                                                                    |
| Denied access and interrupted keyboard blocking show the current repair action                         | `MarketingCaptureTests.testCaptureMenuBar`                                                                                   |
| Journal prompt captures show the current reflection editor                                             | `MarketingCaptureTests.testCaptureWorkspaceMatrix`                                                                           |

| Fixture lifecycle behavior                                                        | Regression                                                                                             |
| --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Ordinary visual activation preserves seeded permission and interrupted-tap health | `DemoFixtureTests.activationPreservesVisualHealth`                                                     |
| Background acceptance activation still refreshes permission                       | `DemoFixtureTests.backgroundActivationRefreshesHealth`                                                 |
| Budget and menu capture failures stop CI before the full layout sweep             | `scripts/xcode-package-layout.test.mjs` verifies both existing matrices are in the preflight selection |

The zero-budget Settings capture normalizes native stepper values to numbers before asserting zero. It accepts numeric and string representations and rejects missing, nonnumeric, and nonzero values.

## Disposable signed updater acceptance

- The real updater case scopes installation to Sparkle's update window and
  stable control identifier, excluding the same-title Touch Bar representation.
  Relaunch uses the vendor's action identifier rather than a duplicated title.
- The offered-version regression executes the UI driver's actual Foundation
  predicate against label-backed, AppKit value-backed, wrong-version, and empty
  text fixtures. Only the real signed updater run establishes displayed content
  and an installed/relaunched candidate.
- Workflow boundary checks keep every upgrade producer command in its validated
  immutable checkout while the UI driver builds from the reviewed harness.
  Retained provenance distinguishes the harness commit from the signed product;
  existing candidate source guards and exact installed-file checks remain active.
- `scripts/signed-installer-acceptance.test.mjs` covers exact-run selection,
  immutable candidate origin/digest/artifact binding, the pinned baseline and
  existing EdDSA key, real runner identity guards, localhost-only feed URLs,
  preservation of signed enclosure fields, foreign-override cleanup refusal,
  and actual loopback HTTP allowlisting, transfer recording, and traversal denial.
- `SignedInstallerAcceptanceTests.testSignedStagingUpgrade` is opt-in and uses
  the real signed app without demo fixtures. It requires the expected update
  offer, Install Update, Install and Relaunch, and a new running process ID.
  The existing fresh-installer walkthrough remains separate.
- The workflow must retain actual UI results, both exact subjects, server
  transfers, cleanup, and final installed-file verification against the mounted
  candidate with its source's artifact verifier. Unit fixtures cannot satisfy
  that runtime result or the owner's populated upgrade/helper acceptance.
- Rollback removes only the disposable user's owned override and loopback
  process. No application source, ATS/TLS policy, signing key, Access policy, production feed,
  or owner preference changes are part of this gate.

- Fresh producer-source coverage: `scripts/signed-installer-acceptance.test.mjs`
  executes the workflow's actual verifier command against historical and modern
  fixtures, preserving rejection of a newer missing-architecture artifact. It
  also rejects non-SHA or output-injection values for the verifier checkout.
  Full artifact verification against real retained bytes remains separate from
  these source-routing fixtures; a historical pass does not waive a newer gate.

- Explicit signed-subject routing: boundary tests accept a newer patch version,
  reject old/same/malformed or missing versions and authority, and reject silent
  latest-candidate selection. Both signed modes bind run, tag, source, digest,
  configuration and EdDSA signature before installation.
- PR checks do not install a retained app. Workflow routing tests require
  explicit dispatched subjects; an executed command fixture confirms fresh UI
  runs only the producer checkout's single signed walkthrough. Unsupported
  producer source fails clearly. The current walkthrough follows the Schedule,
  Extra time and Accessibility steps; only a real signed UI run proves them.
- Release acceptance requires separate fresh-install and pinned-baseline Sparkle
  receipts for the same final subject. Reverting harness changes leaves those
  outcomes unverified and does not alter any owner app or preference.

## Focused Settings capture

- `scripts/extract-screenshots.test.mjs` verifies default full selection, exact
  Settings method selection, rejection before build for an invalid selector,
  and preservation of Xcode's failure exit status.
- CI's manual `settings` scope runs that method on an isolated macOS runner;
  its result establishes only Settings capture acceptance. Normal full CI and
  independent signed installer/upgrade checks retain their existing scope.

Current-main integration preserves license-expiry reevaluation beside the injected enforcement clock. Capture-workflow checks retain unsigned Xcode settings while allowing the independently selected capture scope. Existing lifecycle, expiry, clock, and packaging regressions cover these merge boundaries.

- `release-entitlements.test.mjs` verifies that the capture command forwards
  unsigned Xcode settings; the focused selector is inherited from its job without
  changing that command's signing boundary.

| Release check                                                    | Coverage                                                                                                          |
| ---------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| Shared Astro formatter matches staged formatting                 | `landing/tests/unit/formatter-contract.test.mjs`, included by `landing` site checks after dependency installation |
| Native source/package contracts run without website dependencies | `scripts/landing-contract.test.mjs`, included by native CI script checks                                          |

`BackgroundLifecycleTests.closedWindowsReachLockout` checks its own `AppRouterSpy` for window, activation, and Settings requests instead of the process-wide AppKit window count. Other test suites may create AppKit windows concurrently. Timer-driven lockout and enforcement assertions remain intact.

## CLI beta disclosure

`scripts/user-docs.test.mjs` requires the README, website command-line section, user guide, and internal backlog to identify the CLI as beta. The regression failed before the labels were added. This is a source documentation change; publishing follows the existing website and documentation release workflows. The beta label does not establish launch readiness.

## CLI launch behavior regressions

`CommandParsingTests` checks documented schedule/activity arguments, rejects zero-day export ranges, requires beta help, and prevents legacy override queuing. `BudgetCommandTests` checks persisted grant authority, reset boundaries, preserved consumption after settings edits, exhausted budgets above a new lower limit, and unavailable/corrupt/unsafe runtime files. `CLIReadTests` checks empty JSON arrays, a corrupt SQLite file, and an absent activity store without creating one. CLI read errors now propagate through ArgumentParser to nonzero failure exits. The launch contract and remaining acceptance requirements are in `Documentation/cli-launch.md`.

`ScheduleCommandTests` checks inactive automatic schedules, hours triggers, and pending schedule dates/rules in JSON. Plain schedule output uses the shared weekly review formatter.

`RequestCommandTests` covers extension payloads, empty reasons, pending/denied/missing results, corrupt request files, identical-ID retries, and conflicting-ID rejection using temporary queues. `ScheduleCommandTests` exercises the actual root parser and requires schedule editing to stay available and labeled beta. `AuditCommandTests` covers retained rotations, ISO timestamp filtering, malformed records, and invalid arguments. No test submits live approval requests or mutates the user's enforcement state.

`ProtectedWorkMutationTests` and `ProtectedWorkConcurrencyTests` cover corrupt-state preservation, waiting for the cross-process lock, unsafe lock entries, and retaining all claims from two wrappers. `BreakGlassCommandTests` uses temporary releases and fake shutdown cancellation to cover dry-run precedence and throwing, idempotent revocation. See `Documentation/cli-work-recovery.md` for the dispatch rules and rollback.

`CLIReadTests` also rejects zero-byte databases without initializing schemas and opens valid databases through macOS temporary-directory aliases. Locked database reads must propagate errors. `RequestCommandTests` rejects symlinked sidecar locks and keeps repeated request IDs idempotent.

`scripts/bootstrap-auth.test.mjs` covers Curfew's packages setup/check forwarding. Shared bootstrap v0.1.4 covers local and explicit CI credentials, actual package preflight, token-free installation, and unchanged repeat setup. Its evidence includes 25 Rust tests, 50 Python tests, and 12 native pnpm 10/11 scenarios with 24 real frozen preparations. Consumer acceptance verifies fresh worktrees and does not infer success from the presence of a cache directory.

`DayRuleClockUpdateTests` checks that clock/day-off edits preserve trigger mode, hours limits, exceptions, and omitted values, including a mode changed before queued approval. The app uses the same helper when applying a queued request.

Injected shutdown-runner tests cover no-match, failure exit codes, signals and launch errors without invoking system shutdown commands. CLI recovery failures retain the signed release and return a failing exit. Daemon failure tests prove failed cancellation keeps retry state and failed dispatch never becomes an issued shutdown. These paths reuse existing audit event shapes and preserve development disarm.

`CLIInstallationTests` covers read-only planning, interrupted and repeated installation, conflicting commands, linked profiles, explicit shell directories, busy locks, concurrent profile edits, native zsh/bash PATH loading, and preservation of ACLs, extended attributes, and a non-default supplementary group. `Tests/Packaging/cask_cli_test.rb` exercises Homebrew's native linker in disposable destinations; the existing uninstall test injects its command sink. `scripts/homebrew-cask.test.mjs` checks checksum-bound cask updates.

`CLIStandardsTests`, `CLIQueueErrorTests`, and `CLIProcessTests` cover JSON envelopes, duration units and overflow, stable errors, help parity, completion, global flags, repeat-option rejection, terminal width, paging, interruption, and quiet closed-pipe exits. `Tests/CLI/standards_acceptance.py` uses private terminals and subprocesses. CI installs fish for native shell acceptance.

`ProtectionStoreWriteBoundsTests` requires recovery releases and aggregate protected-work claims to remain within their readers' limits before publication. Oversized writes and renewals preserve prior readable state. `MCPGrantRecoveryTests`, shared receipt/journal tests, and queue acknowledgement tests cover restart recovery, exact identity, multiple unacknowledged grants, uncertain writes, legacy migration, and bounded runtime persistence. The operational contract is in `Documentation/cli-request-recovery.md`.

`CLIDataErrorTests` requires corrupt runtime records to return data error 65. The public documentation test checks the Homebrew install and upgrade commands and the beta schedule preview. The tap's native workflow verifies released-artifact installation separately from the Curfew source checks.

`MCPRequestPruneTests` covers read-only preview, unchanged repeated cleanup, recovery protection inside the queue lock, and records changed since preview. `RequestPruneCommandTests` verifies that the command is available from the root parser.

`CLIStandardsTests` also checks beta help at every command path and requires a usage error for an empty command argument.

The deployment-host check requires CLI and website guide links to use the configured site origin. Website contract tests accept formatter whitespace around the account link. Native `brew style` checks the cask that matches the public tap. The isolated install and upgrade receipts are recorded in `Documentation/cli-installation.md`.

`release-candidate.test.mjs` runs the release notes preflight with missing, wrong-version, and matching notes. Signed Sparkle acceptance still requires the exact candidate artifact and its own hosted receipt.

`MCPGrantRecoveryTests.restartAfterUnacknowledgedSchedule` reproduces the overwritten edit after a failed queue acknowledgement and model restart. `LocalScheduleJournalTests` verifies durable schedule and cooldown recovery, legacy request IDs, stale writers, and corrupt-state preservation.

## Routine production updates

`scripts/publication.test.mjs` verifies that a routine update accepts an approved published predecessor and healthy same-configuration services. It rejects a different live feed, an issuer source mismatch, active maintenance, and a mismatched public release manifest. An exact candidate feed supports retries. The default cutover test still requires maintenance.
The live verifier tests separate deadlines for metadata and the full DMG transfer.

## Release notes navigation

The website acceptance suite follows the homepage, release archive, and download links with JavaScript disabled. `scripts/publication.test.mjs` verifies version navigation and excludes unreleased notes from the derived public archive. The live release verifier checks the same navigation after deployment.

## Signed enforcement observation and receipt boundaries

- `scripts/signed-enforcement-evidence.test.mjs`: exact artifact binding, disposable
  identity, healthy warning/locked/working observations, monotonic real cooldown
  and hold durations, short-hold rejection and forbidden driver side effects.
  Independent Node 24.22.1 execution: 12 expected missing-export RED assertions,
  followed by 12/12 GREEN with unchanged tests. This does not attest a signed run.
- `SignedEnforcementAcceptanceTests.testSignedWarningLockoutAndOverride`: opt-in
  production-bundle UI driver with actual CLI readback and screenshot attachments.
  It requires existing onboarding/automatic-schedule consent, disables no policy,
  and writes a scoped receipt only after all assertions pass. No execution yet.
- `.github/workflows/signed-installer-acceptance.yml`: PR-only build-for-testing
  compiles the driver without installing/launching the signed app or granting
  permissions; the pure receipt tests run beside existing installer boundaries.
  A prepared disposable enforcement fixture and actual signed run remain open.

## Liquid Glass materials and live snapshot harness

- `Use system Liquid Glass only, with a solid panel under Reduce Transparency and an outline under Increase Contrast.`
  - `HorizonGlassTests` (look resolution; both glass button styles and panels render in every look)
  - `LiquidGlassThemeTests/"System glass modifiers produce renderable view hierarchies in both appearances"`
  - `LiquidGlassThemeTests/"Lockout visual configuration maps accessibility reduction flags deterministically"`
- `Horizon foundation: hold to confirm, icons, menu bar glyph and tokens.`
  - `HoldToConfirmTimerTests` (fill, confirm once at the duration, early release cancels, VoiceOver confirms immediately)
  - `HorizonSymbolTests` (every symbol exists in SF Symbols)
  - `HorizonMenuBarGlyphTests` (sun height by countdown, resting on the line, locked, Sunrise, template image)
  - `HorizonTokensTests` (three radii, seven spacing steps, rounded type roles that scale)
  - Not covered by unit tests: haptic feedback on hardware, keyboard focus order on screen, shader output on screen and in the saver host.
- `Render full-window snapshots into build/screenshots using live in-process NSWindow and ImageRenderer.`
  - `DestinationSnapshotTests.testRenderSpineDestinations`
  - `DestinationSnapshotTests.testRenderCurrentMarketingScreens`
  - `DestinationSnapshotTests.testRenderPresenceReminderControls`

## Horizon lock, warnings, transitions and screen saver handoff

- `The default voice is one swappable voice pack.`
  - `VoicePackTests` (every table line, composed lines, singular minutes, no banned words, exclamation marks or dashes)
  - `LockHeadlineTests`, `LiteralCopyTests/"The lock's headline is a statement, not a status report"`
- `Warnings carry the stage line and a countdown; notifications are titled by time to curfew.`
  - `LockScreenTests/"Warning notifications are titled by time to curfew with the stage line as body"`
  - `LockScreenTests/"The notice counts down in minutes and seconds and reads as time to curfew"`
  - `LockScreenTests/"Early notices can be dismissed; the last five minutes stay"`
- `The lock's words, lead-in, VoiceOver sentence, override composer and close-out.`
  - `LockScreenTests` (locked, lead-in, other states, accessibility summary, composer states, close-out question and day lookup, close-out recording)
- `Arriving and leaving.`
  - `LockTransitionTests` (waits to be seen, no restart, shared across displays, order of the move, Reduce Motion, leaving and relock, windows leave only after their fade, the lock window's sky from the sky in view to night, anchored curfew)
  - `LockSceneSkyTests` (night at curfew, model frame deep in the night and in the lead-in, short nights, real moon phase, blend ends)
- `Screen saver handoff follows the owner's rule.`
  - `RestSaverChoiceTests` (every branch, the option's visibility, a saver starting during a launch)
  - `RestSaverLauncherTests` (running engine untouched, selected saver without receipt, Curfew's saver stopped without receipt)
  - `LockScreenTests/"The selected saver is read from the screen saver preferences"`, `/"Start the screen saver is offered only when a handoff is allowed"`
- `Snapshots: just snapshot writes curfew-lock-night, -close-out, -lead-in, -override-typing, -override-cooling, -override-ready and curfew-notice-{30,15,5,1}-{light,dark} and curfew-notice-15-hover-dark` (`LockSnapshotTests`).
  - Not covered by unit tests: the real lock on hardware (focus, kiosk, arrival under a saver or after display sleep, the leaving fade), Liquid Glass rendering (snapshots use the Reduce Transparency alternative), and the saver's full-screen receipt.
- `The close-out and the override composer keep keyboard focus after the arrival.`
  - `LockTransitionTests/"The lock's words follow the sky's frames only while the arrival plays"`
  - `CurfewUITests/testReflectionTypingSurvivesClockTicks`
- `The lock clock, Today's headline and the Sunrise headline read as text.`
  - `SunriseGateHeadlineTests`
  - `CurfewUITests/testRestScenesHaveReadableAccessibleControls`, `/testResolvingReflectionMakesRoomForTheQuietClock`, `/testWorkspaceHasReadableAccessibleControlsWithoutRestCoveringIt`
- `The Curfew helper row asks for approval without a restart agent.`
  - `CurfewHelperStatusTests/"A helper or login item awaiting approval asks for it even without a restart agent"`
  - `MarketingCaptureTests/testCaptureDistinctSettingsStates` (helper-approval, login-approval)
  - `CloseOutClickTests` (a click on the answer lands on its text view)
  - `LockTransitionTests/"The clock takes VoiceOver focus only when nothing on the lock waits for words"`
  - `CloseOutClickTests/"The close-out's first written question takes focus when it appears"`

## WindowServer sleep crash and performance audit

| Behavior                                                                                                                                                                                                                                                                 | Verification                                                                                                                                                                                                                                                                                                       |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Warning, lockout, floating timer, and daybreak overlays preserve existing `NSHostingView` instances across repeated ticks, skip redundant window-frame writes, and prune disconnected display windows cleanly                                                            | `OverlayWindowLifecycleTests` (`warningReconciliationPreservesHostingViewAndUpdatesInPlace`, `lockoutReconciliationPreservesHostingView`, `timerReconciliationPreservesHostingView`, `staleDisplayWindowsArePruned`), `DaybreakOverlayReconciliationTests`                                                         |
| Display sleep/wake notifications drive `DisplayActivityState.areDisplaysAsleep` and gate `HorizonSkyView` animation updates                                                                                                                                              | `OverlayWindowLifecycleTests.displayActivityStateTracksSleepAndWakeNotifications`                                                                                                                                                                                                                                  |
| Unchanged 1 Hz ticks skip `CurfewObservedStatusPublisher` disk locks/reads, `workedMinutesToday` SQLite queries in `.time` mode (and repeated `.hours` ticks), pre-deadline `protectedWorkContext()` scans, and redundant `snapshot` construction in `menuBarHeaderLine` | `CurfewObservedStatusTests.unchangedTicksWithinRefreshIntervalSkipDisk`, `TickPerformanceTests` (`shutdownWorkflowSkipsProtectedWorkContextBeforeDeadline`, `workedMinutesTodaySkipsTimeModeAndCachesHoursMode`, `weeklyReflectionsMemoizeByWeekAndMutationCount`, `menuBarHeaderLineMatchesStatusLineWhenLocked`) |
| `LiveProtectedWork` does not invoke process or login-session enumerators when policy disables those sources                                                                                                                                                              | `LiveProtectedWorkTests.monitorSkipsDisabledSources`                                                                                                                                                                                                                                                               |
| `AuditLog.emitIfChanged` skips detail closure evaluation when state is unchanged; `AuditLogWriter` tail-seek recovers the trailing hash across logs >32 KB                                                                                                               | `AuditLogWriterTests.emitIfChangedSkipsDetailWhenUnchanged`, `AuditLogWriterTests.chainSurvivesLargeSegmentTailRead`                                                                                                                                                                                               |
| `TaskBrowserEnforcementController.refresh(at:)` suppresses redundant `objectWillChange` notifications when the view model is equal                                                                                                                                       | `TaskBrowserEnforcementControllerTests.unchangedRefreshSkipsObjectWillChange`                                                                                                                                                                                                                                      |
| `DaemonLocalCommandBackend` skips rewriting an unchanged shadow file and `MCPRequestQueue.pruneResolved` skips rewriting when nothing is pruned                                                                                                                          | `DaemonCommandBackendTests.localBackendSkipsRedundantShadowWrite`, `MCPRequestQueueTests.pruneSkipsRewriteWhenUnchanged`                                                                                                                                                                                           |

All 96 XCTest cases and 1,012 Swift Testing cases in `CurfewTests`, all 140 tests in `CurfewKit`, SwiftFormat `--lint` (0 of 499 files), strict SwiftLint (0 violations across 358 files), and the Debug macOS build pass after the final Swift edit. `CurfewUITests` and an overnight hardware sleep/wake stress test were not run in this change and remain separate verification steps.

## Full-screen lockout coverage and immersive warnings

- `OverlayPanelTests` verifies `OverlayPanel` inherits `NSPanel`, accepts key/main status (`becomesKeyOnlyIfNeeded` matching `ignoresMouseEvents`), leaves `constrainFrameRect(_:to:)` unconstrained across the menu bar and notch, powers `makeDaybreakWindow`, and places lockout panels one level above `.screenSaver`.
- `OverlayWindowConfigurationTests` verifies warning, lockout, and daybreak configurations use `[.borderless, .nonactivatingPanel]` and `.ignoresCycle`.
- `FullScreenLockoutModeTests` verifies `.coverAndRecover` default, legacy JSON decoding without `fullScreenLockoutMode`, and round-trip encoding for every mode.
- `FullScreenSettingsPresentationTests` verifies distinct, sentence-cased Settings titles and descriptions for `FullScreenLockoutMode`, alongside Settings category snapshots (`DestinationSnapshotTests/testRenderSettingsCategories`, `testRenderSettingsDetailsAndDarkAppearance`).
- `EnforcementHealthTests` and `EnforcementHealthWiringTests` verify `.degradedSecureInput` precedence, non-Accessibility remediation state, `lockout.secure_input_detected` wire token, and rising-edge audit logging on `CurfewAppModel`.
- `LockoutFocusControllerTests` verifies hiding ordinary windows before activation on `engage()` and restoring them on `release()`.
- `LockoutCoveragePolicyTests` verifies audit timing, immediate audits after a change, no audits while displays sleep, the system and assistive allowlist (including `AutomationModeUI`), the 35% threshold, the order and timing of recovery steps, and each `FullScreenLockoutMode`.
- `LockoutCoverageMonitorTests` verifies recovery without ticks, Space-change notifications, stopping after recovery, standing down for the password screen and screen saver, cancelling scheduled recovery on release, and reading the window list.
- `OverlayPanelTests` also verifies that a configured panel keeps its configured window level.
- `FullScreenLockoutTests` (UI, isolated CI Mac) verifies that the real lock covers TextEdit in full screen and stays in front after a return to TextEdit.
- `LockoutShortcutPolicyTests` verifies `Ctrl+Cmd+F` and `Fn+F` full-screen toggles are blocked while `Ctrl+Option+Arrow` VoiceOver navigation passes through.
- `LockoutGesturePolicyTests` verifies the whole Dock gesture stream (raw event types 29, 30 and 31) is included in `LockoutKeyInterceptor.lockoutEventMask` and dropped while `scrollWheel`, pointer motion, and clicks stay untouched.
- `WarningNoticeCoordinatorTests` verifies the notice window keeps `.ignoresCycle` without joining every Space, notch-safe `screenFrame` notice anchoring across desktop and full-screen Spaces, and that a taller notice with an action row keeps its top edge (`noticeFrameTakesTheFittedHeight`). The notice's actions, auto-dismiss and expiry are in `WarningNoticeInteractionTests`; per-Space windows are in `SpaceWindowsTests`.
- `ImmersiveWarningOverlayTests` verifies when the overlay windows show (`overlayVisibility`), the continuous dusk read from the curfew and a pinned demo clock (`overlayDuskIsContinuous`), that a window made on a newly visited Space does not replay the shimmer (`shimmerPlaysOnlyOnStageEntry`), `T-30`/`T-15` entry shimmer eligibility, and the final-10 s border pulse with Reduce Motion/Transparency behavior. `FeatureBehaviorTests/warningDimIsAVignette` covers the dim's edge, center and flat opacities. `LockSnapshotTests.testRenderWarningOverlays` renders the unified overlay at 1440×900, including two Reduce Transparency cases, and `testRenderWarningNotices`/`testRenderWarningNoticeHover` render the notice with its actions.
- `WarningSoundPlayerTests` verifies backward-compatible `warningFallbackSoundEnabled` persistence, per-day `WarningSoundPolicy` cue emission when notifications are denied, `SystemWarningSoundPlayer` suppression when authorized or disabled, and `CurfewAppModel.tick()` forwarding.
- A Debug build on a real Mac covered another app's full-screen Space at level 1001 and stayed in front after that app was activated twice. When the app then drew a window above the lock, Curfew moved it out of full screen and put the display to sleep within about five seconds.
- Not yet automated or verified: a cancelled display sleep, Split View, several displays with separate Spaces, Secure Keyboard Entry, production time-sensitive notification entitlement, and signed-build hardware acceptance.

## Curfew and Sunrise reliability

- `SunriseGateTests` verifies that an override past unlock delays Sunrise, and that an override that ends back inside the lock opens nothing.
- `SunriseWakePlannerTests`, `SunriseScheduleIndependenceTests`, `RestSceneSnapshotTests` and `LockScreenTests` verify that a wake at unlock is planned, accepted by the helper and shows no brightening first.
- `SunriseNextMorningTests` verifies that the next wake is registered once, survives an early dismissal, and still respects the battery exclusion.
- Not yet automated or verified: a time zone change on a running Mac, and a wake from real sleep.

## Architecture and dependency injection refactoring (Wave 1)

| Behavior                                                                                                                                                                                                                                                                     | Verification                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Independent `CurfewAppModel` instances isolate audit, presence, enforcement ownership, device-status, weekly memoization, and one thing cache runtime state without cross-instance leakage                                                                                   | `AppArchitectureIsolationTests` (`modelsIsolateRuntimeState`, `oneThingCacheIsIsolated`)                                                                                                                                                                                                                                                                                                                                                                                                                |
| `AccountSyncEngine`, `AccountEnrollmentController`, and `TaskBrowserEnforcementController` publish state changes through `@Observable` (`withObservationTracking`) and skip unchanged refreshes                                                                              | `AppArchitectureIsolationTests` (`accountSyncEnginePublishesViaObservation`, `accountEnrollmentPublishesViaObservation`, `browserControllerPublishesViaObservation`), `TaskBrowserEnforcementControllerTests.unchangedRefreshSkipsObjectWillChange`                                                                                                                                                                                                                                                     |
| `CurfewAppModel` accepts an injected `ShutdownControlling` collaborator in `init(shutdownController:)` and skips system sleep/shutdown side effects                                                                                                                          | `AppArchitectureIsolationTests.modelAcceptsShutdownControllerInjection`                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Settings and first-run setup share one account enrollment, and it is built only when one of them opens                                                                                                                                                                       | `AppArchitectureIsolationTests.accountEnrollmentIsSharedAndLazy`                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `EnvironmentValues.areDisplaysAsleep` defaults to awake and carries the value of an injected `DisplayActivityState`                                                                                                                                                          | `AppArchitectureIsolationTests.environmentCarriesDisplaySleep`                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `OverlayWindowReconciler`, `NativeAccountSyncWireMapper`, `AccountDeviceIdentityStore`, `AccountReadyReauthorization`, `PrivilegedHelperRepairRunner`, and standalone `Curfew/UI/Settings/` panel views replace 22 `Type+Part.swift` extension files and keep their behavior | `OverlayWindowLifecycleTests`, `OverlayPanelTests`, `RestWindowAppearanceTests`, `RestWindowModalAccessibilityTests`, `DaybreakOverlayReconciliationTests`, `NativeAccountSyncMappingTests`, `ReadyAccountReauthorizationSafetyTests`, `HelperRepairIntegrationTests`, `ThemeConsistencyTests`, `PresentationStateTests`, `LiteralCopyTests`, `SystemSurfaceBehaviorTests`, `OnboardingAndUIBehaviorTests`, `SettingsSnapshotTests`, `DestinationSnapshotTests`, `scripts/protection-settings.test.mjs` |
# SSH enrollment and encrypted schedule sync

The SSH enrollment work tracks a headless OAuth session, the existing-account
Recovery Key path, and encrypted settings records separately. A successful
account status poll must not count as a settings-sync acknowledgement.

- `HeadlessAccountOAuthTests/testSignInWithoutWindowProvidesAuthorizationURL`
  exercises authorization without a presentation window.
- `AccountEnrollmentCompletionTests` exercises recovery of an existing account.
- `AccountStatusSyncTests/testCoordinatorPollDoesNotConfirmEncryptedSettingsSync`
  distinguishes a coordinator poll from synchronized settings.
- `AccountEncryptedRecordWireTests` covers protocol encoding and canonical
  signatures, and `NativeAccountSyncTransportTests` covers record retrieval.
- `NativeAccountSyncTransportTests/testFirstAccountPullQueuesRemoteScheduleWithoutReplacingDeviceIdentity`
  queues a pulled schedule through the local cooldown and keeps the device's
  enrollment.
- `AccountEncryptedSettingsStatusTests` keeps a poll alone pending, marks
  synchronized only after a poll and a settings read in either order, keeps
  local pending changes pending, and requires a fresh read after going offline.
  `NativeAccountSyncTransportTests/testSettingsReadWithNoRecordsConfirmsTheRead`
  confirms an empty read, and the rejected-schedule tests confirm nothing.
  `DemoAccountFixtureTests` checks the helper fixtures reach synchronized and
  resolve to "Remote locks are not ready" and "Remote locks are unavailable".
- `AccountSchedulePayloadTests` decodes the curfew-protocols 0.0.16 shared
  vectors: the `account-schedule-v1` payload with time, hours, and combined
  days, the rejected `account-schedule-unknown-exception` payload, and the
  signed `accountScheduleRecord` with a fractional timestamp. It also rejects
  out-of-contract hours limits, times, modes, and unknown keys.
- `NativeAccountSyncTransportTests/testSignedRecordWithInvalidScheduleIsRejected`
  and `testSignedScheduleWithUnknownPropertyIsRejected` fail closed on a
  validly signed but malformed schedule.
- `NativeAccountSyncTransportTests/testOlderSignedRecordCannotRollBackAcceptedSettingsVersion`
  and `testRelaunchedTransportStillRejectsAnOlderSignedRecord` reject rollback
  within a session and after a relaunch.

These tests describe work in progress. They do not establish a signed release,
successful account enrollment, or convergence on either Mac.
