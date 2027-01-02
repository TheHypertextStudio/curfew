# Settings layout

This note is for maintainers editing Curfew's Settings window. Keep controls in their named category and verify navigation, bindings, feature gates, and compact-window renders before shipping.

## Decision

Settings uses ten categories: Protection, Warnings and limits, Rest screen, Presence, Shutdown, Protected work, Account, Integrations, Advanced, and About. Titles are sentence case. Each selection displays one page. Protection remains the initial page after the rebase. Existing enforcement and integrations identifiers remain stable.

The previous Enforcement tab placed permission health, extension budgets, warning intervals, camera consent, shutdown, and process lists in one long scroll view. Users had to search unrelated controls to change one setting. A sidebar keeps the categories visible while each page displays only its own controls.

Protection opens with a verdict card: one tile and one sentence that say whether this Mac is ready for curfew. `ProtectionPage` decides the card's sentence, the order of the groups and which row's button is the page's one primary button. Rows that need the person come first, in the order setup, Curfew helper, shortcut blocking, and the most urgent row's fix uses the filled ember button. While setup is unfinished it is the first group, with "Continue setup…" on its own row. Once setup is finished the Setup group goes away and "Review setup…" sits on the verdict card. Two minimum-window UI regressions showed that a setup button at the bottom of the form falls below the window at 760×520, so the review button stays at the top of the page. Each group's header names the subject and its row title states the state ("On", "Needs attention", "Paused", "Not finished"). Shortcut blocking reads "Paused" while another app's Secure Keyboard Entry holds keystrokes from Curfew. It still counts in the verdict and sorts to the top, but it has no button, so the next fixable row keeps the primary button. The card's tile is a night sky when nothing needs the person and dusk when something does.

Less common warning controls, process lists, integration setup, and camera data details expand on request. Permission state, camera consent facts, shutdown limits, and the consequences of declared work remain visible. Collapsing the entire previous page would reduce its height but would leave unrelated settings mixed together, so the layout uses separate destinations.

This component diagram shows the Settings navigation and its pages.

```mermaid
flowchart LR
    Navigation[Settings navigation] --> Protection[Protection page]
    Navigation --> Limits[Warnings and limits page]
    Navigation --> Rest[Rest screen page]
    Navigation --> Presence[Presence page]
    Navigation --> Shutdown[Shutdown page]
    Navigation --> Work[Protected work page]
    Navigation --> Account[Account page]
    Navigation --> Integrations[Integrations page]
    Navigation --> Advanced[Advanced page]
    Navigation --> About[About page]
```

## Rows, help text and footers

Panes build every group from the components in `SettingsControls.swift`, so no pane lays out help text by hand. `SettingsGroup(_ title:footer:)` is a box with an optional footer for text about the whole group. Rows are `SettingsToggleRow`, `SettingsValueRow`, `SettingsPickerRow` and `SettingsActionRow`, built on `SettingsRow`; each takes a `detail` line shown under its label and a `tone` (`.secondary` or `.warning`), and the control aligns with the label's first line. Status attaches as a row's `detail`. A warning with an action is one `SettingsActionRow` with `tone: .warning`; a `nil` `actionTitle` leaves a status row. A warning detail carries a small triangle because the warning hue sits close to the ember accent. `prominent: true` gives the one most urgent fix on a page the filled ember button, and row buttons use 13 point labels to match row text. Disclosure labels use `SettingsRowLabel`. Dividers separate controls only, and groups do not mix icon-led rows with plain ones.

## The Curfew helper

The restart service, the privileged helper and the login item are three registrations, but the person only needs to know whether this Mac stays locked if Curfew quits. Protection shows them as one "Curfew helper" row: one status sentence and at most one action, resolved by `CurfewHelperStatus`. Every state that needs attention outside a lock offers an action: allow in System Settings, set up, reconnect, or quit and reopen Curfew when reconnecting in place is refused. During a lock the row offers nothing and says the fix waits until curfew lifts, and the helper cannot be removed.

Helper error text stays split between diagnostics and user copy. `PrivilegedDaemonRPCError` carries `diagnosticCode` and `diagnosticDescription` for `helperLogger`, and its `errorDescription` uses the same plain `"Curfew helper"` wording as `CurfewHelperStatus` without exposing heartbeat, code-signature, or daemon terminology. `PrivilegedHelperManager` keeps raw OS error strings in `lastError` for diagnostics only and publishes `lastUserError` (for the uninstall failure alert) and `removalError` (scoped to removal failures under `"Remove the Curfew helper"`). Rolling this back requires no data migration.

Developer detail (Docket poll times, native host state, raw selector identifiers, the local HTTP server and its port) appears only in the development flavor or with `CURFEW_DIAGNOSTICS=1`, through `SettingsDeveloperDetail`.

The schedule's lock trigger (at curfew, after hours worked, or whichever comes first) is one control under the weekly schedule. Day rows carry only their times and day-off switch. Turning on shutdown after curfew asks macOS for Automation access immediately, so the prompt never first appears during a real shutdown at night.

Sunrise settings still live inside the Rest screen page, which another change owns. A separate Sunrise destination waits on that page being split.

## Control refinement

The second October 4 pass uses native switches at the trailing edge and aligns numeric values with their steppers. Extension and override counts share a row with their durations. Short descriptions distinguish delaying scheduled lockout from temporarily unlocking during lockout. The grouped rows fit the normal window without pushing the warning summary below it.

Camera controls and reminder controls occupy separate panels. The camera introduction states the detection limit in two sentences. Privacy facts remain above the switch. Local AI settings state readable data and lockout limits before enabling access, while a disclosure retains the full request and shutdown authority explanation. Disabled reminder values dim with their native controls. Process editors use an inset surface, and Chrome setup has a heading and description when collapsed.

These changes retain native controls instead of introducing custom switch behavior. They preserve all setting bindings, numeric bounds, consent actions, and stored values. Numeric values use locale formatting, and accessible stepper labels distinguish extension and override counts and durations. Existing catalog records remain intact.

## Action feedback

A button whose action leaves no other mark on screen, such as Copy, confirms
that it ran. `ActionFeedbackButton` shows a check and a past-tense label, such
as "Copied", for three seconds, then returns to its label. If the action
throws, it shows "Try again" for the same three seconds. VoiceOver announces
the result. The button lays out every label at once, so it keeps the width of
its longest label and the row does not shift. A second press during the done
state restarts the three seconds.

Use it through `SettingsActionRow(doneTitle:)` in Settings, or directly
elsewhere. Do not use it when the action already changes the screen, such as
closing a panel or opening a page, because the change is the confirmation.
This matches the action feedback rule in the Docket design system.

## Invariants and validation

The layout retains permission actions, feature and license gates, enrollment state, warning normalization, uninstall confirmation, and upstream account recovery. It changes no stored settings, enforcement decisions, or protocol fields. Protection contains helper setup. Enrolled accounts do not see the stopped legacy iCloud service. Review fixtures retain their intended destination.

The original introduction and local-assistant summary regressions failed before implementation. The October 20 rebase added failing-first coverage for the restored five-minute override wait. After the October 23 rebase, the merged suite passed 998 Swift Testing cases and 96 XCTest cases. All 134 package tests, 187 repository checks, formatting, and strict lint also pass. The rebase retains upstream app identities, setup routing, and the pinned formatter. The unsigned Debug build passes. October 23 live fixture checks reached all nine categories, verified arrow keys and accessible stepper values, and restored a 30-to-35-minute edit to 30. Public help now names the same categories and controls.

Native captures cover all nine categories at 900×680, compact controls at 760×580, expanded details, both appearances, and disabled reminders. Live checks reached all nine pages, changed pages with arrow keys, expanded camera privacy details without enabling capture, and changed the protected-work delay from 30 to 35 minutes before returning it to 30. Accessibility labels exposed names and values. Live selected-row contrast is readable; offscreen AppKit bitmap capture cannot composite native sidebar selection correctly.

Five focused Settings UI tests pass after repairing the generated runner’s invalid resource signature with an ad-hoc signature. Both minimum-window failures were observed before the setup-heading fix and now pass. The full UI suite, spoken VoiceOver, and signed-app permission acceptance remain unverified. Unsigned results do not establish signed distribution behavior. Rollback requires no data migration.

## Theme tokens

Settings follows the system appearance on the paper and ink tokens with ember
as the only accent for controls. Panels use the 20 point panel radius and
controls the 8 point control radius (`CurfewRadius`); spacing uses the steps
4, 8, 12, 16, 24, 40 and 64 (`CurfewSpacing`), with 24 between panels.

## Window and sidebar

Settings is a `NavigationSplitView`, like the main window. The window keeps its
title for the Window menu and Mission Control but does not draw it, so the
traffic lights sit on the sidebar and the page title is the only title. The
sidebar toggle is removed on the sidebar column, and the sidebar uses the same
opaque `canvasStrong` surface the main window uses off Today.

Each sidebar icon is a white glyph on a small coloured tile, as in System
Settings. The tile colours (`SettingsSection.tileTint`) are stops from the
Sundown sky in `HorizonPalette.standard`: ember for Protection, dusk coral for
Warnings and limits, night indigo for Rest screen, a deepened sunrise orange,
last-hour violet for Presence, plum for Shutdown, day blues for Protected work
and Account, rose for Integrations and warm grey for Advanced and About. The
tiles carry the brand in Settings while the rows stay plain native controls.
Sidebar labels use regular weight because the system bolds the selected row.
