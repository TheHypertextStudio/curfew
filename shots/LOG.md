001-m1-engine-tests-red.png — The new work-block engine tests fail because the engine does not exist yet.
android-001-failing-allowlist-tests.png — The new work-block allow-list policy tests fail first because the allow-list mode does not exist yet.
002-m1-engine-tests-green.png — The work-block engine now passes all 10 tests.
android-002-allowlist-and-sources-green.png — The allow-list policy, schedule, calendar, Docket and merge tests now pass.
003-m1-docket-wiring-red.png — Tests for feeding Docket tasks and saved profiles into work blocks fail first.
004-m1-settings-ui-test-red.png — The UI test for Settings > Work blocks fails first because the page does not exist yet.
android-003-docket-client-and-reboot-tests.png — The ported Docket active-work client and the reboot-resume persistence tests pass.
005-m1-settings-work-blocks-page.png — Settings now has a Work blocks page with the current block and saved profiles.
android-004-protection-screen-copy.png — On the Pixel, the protection screen now says a focus block allows only default work apps and labels the toggles as bedtime-only.
android-005-work-block-settings.png — On the Pixel, the new work-block settings show the schedule, calendar and Docket sources and the allow lists.
android-006-add-window-dialog.png — On the Pixel, the add-work-window dialog picks days, times and a profile, but the From button wraps onto two lines.
android-007-schedule-window-saved.png — On the Pixel, a saved weekday 9:00 AM to 12:00 PM work window appears in the weekly schedule.
android-008-allow-list-picker.png — On the Pixel, the allow-list picker lists launchable apps found through queries, without QUERY_ALL_PACKAGES.
006-pixel-sleep-as-android-dumpsys.png — On the Pixel, Sleep as Android's accessibility service is installed but not enabled or bound; it blocks with an overlay window and full-screen intents instead.
007-pixel-sleep-as-android-manifest.png — Sleep as Android's accessibility service declares isAccessibilityTool=false, so Advanced Protection blocks it too.
android-009-advanced-protection-notice.png — On the Pixel with Advanced Protection on, Curfew now says it cannot block apps and offers a button to open Advanced Protection.
008-m2-app-policy-tests.png — The macOS app allow-list policy passes its tests (safety set, breaks, failing closed, termination after two failed hides, privacy-minimal audit). The 'Add to this block' test fails first.
009-m2-app-hider-tests.png — The Mac app hider passes its tests: it hides a blocked app, brings back the last allowed one, never hides the safety set, does nothing without a block, and quits an app that refuses to hide twice.
android-048-pixel-picker-screen-time.png — On the Pixel 8 Pro, the "Block at bedtime" picker shows each app's screen time this week under its name (main 4dce4ab).
