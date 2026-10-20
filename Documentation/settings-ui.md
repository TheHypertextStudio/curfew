# Settings layout

This note is for maintainers editing Curfew's Settings window. Keep controls in their named category and verify navigation, bindings, feature gates, and compact-window renders before shipping.

## Decision

Settings uses eight categories: Lockout, Presence, Shutdown, Protected Work, Account, Integrations, Advanced, and About. Each selection displays one page. Lockout remains the initial page. Existing enforcement and integrations identifiers remain stable.

The previous Enforcement tab placed permission health, extension budgets, warning intervals, camera consent, shutdown, and process lists in one long scroll view. Users had to search unrelated controls to change one setting. A sidebar keeps the categories visible while each page displays only its own controls.

Less common warning controls, process lists, integration setup, and camera data details expand on request. Permission state, camera consent facts, shutdown limits, and the consequences of declared work remain visible. Collapsing the entire previous page would reduce its height but would leave unrelated settings mixed together, so the layout uses separate destinations.

This component diagram shows the Settings navigation and its pages.

```mermaid
flowchart LR
    Navigation[Settings navigation] --> Lockout[Lockout page]
    Navigation --> Presence[Presence page]
    Navigation --> Shutdown[Shutdown page]
    Navigation --> Work[Protected Work page]
    Navigation --> Account[Account page]
    Navigation --> Integrations[Integrations page]
    Navigation --> Advanced[Advanced page]
    Navigation --> About[About page]
```

## Control refinement

The second October 4 pass uses native switches at the trailing edge and aligns numeric values with their steppers. Extension and override counts share a row with their durations. Short descriptions distinguish delaying scheduled lockout from temporarily unlocking during lockout. The grouped rows fit the normal window without pushing the warning summary below it.

Camera controls and reminder controls occupy separate panels. The camera introduction states the detection limit in two sentences. Privacy facts remain above the switch. Local AI settings state readable data and lockout limits before enabling access, while a disclosure retains the full request and shutdown authority explanation. Disabled reminder values dim with their native controls. Process editors use an inset surface, and Chrome setup has a heading and description when collapsed.

These changes retain native controls instead of introducing custom switch behavior. They preserve all setting bindings, numeric bounds, consent actions, and stored values. Numeric values use locale formatting, and accessible stepper labels distinguish extension and override counts and durations. Existing catalog records remain intact.

The introduction and local-assistant summary regressions failed before their changes. The final unsigned suite passed 796 Swift Testing cases and 61 XCTest cases. Expanded details, dark appearance, and disabled reminders have native captures. Formatting, strict lint, and the Debug build pass. Live keyboard navigation and VoiceOver checks remain pending. The UI connection initially reported a stale lock state; resetting it restored Finder access. macOS then locked the screen after its configured 60-second idle interval while the UI runner started.

## Invariants and validation

The layout retains the model's bindings, permission request actions, feature and license gates, account enrollment controller, warning normalization, and uninstall confirmation. It changes no stored settings, enforcement decisions, wire fields, or account records. Opening or changing a page does not arm enforcement or start camera capture.

The October 4, 2026 regression tests check the category labels, existing identifiers, and navigation between Lockout, Presence, and Protected Work. Native captures use 900-by-680 and 760-by-580 windows rather than a multi-screen image. Existing browser-integration actions retain coverage. Current documentation follows the new category paths. The string catalog retains its prior records and adds the new category and disclosure wording.

The first layout pass passed 794 Swift Testing cases and 60 XCTest cases. Formatting, strict lint, the Debug build, and 14 landing/release contract tests passed. The native captures show all eight pages, shipping Integrations, and compact reminder and protected-work controls.

The initial UI runner had an invalid bundle signature. Re-signing the generated test artifact fixed that defect. The later screen lock came from the macOS screen saver, as confirmed by loginwindow logs on October 4 at 22:05:22, rather than Curfew enforcement. A temporary keep-awake assertion now covers the remaining checks without changing lock-screen preferences. The navigation tests remain pending.

Unsigned renders cannot establish live signed-app TCC behavior. Release and Cloudflare account prerequisites remain separate from this layout change. Reverting the layout requires no migration, but it restores the previous long Enforcement page.
