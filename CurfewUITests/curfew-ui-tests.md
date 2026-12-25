# CurfewUITests

Foreground UI launch tests using XCTest.

## Files

### `CurfewUITests.swift`

Contains semantic fixture tests for onboarding gates, warning/lockout surfaces,
override friction, v0.1 integration visibility, helper errors, and Sparkle.

### `SetupWalkthrough.swift`

Moves first-run setup from the account screen to the schedule question or the
permission screen. A setup screen's buttons wait for the sky before they rise
in, up to about two seconds after a long sweep such as curfew to sunrise. They
are in the accessibility tree before they can take a click, so each move waits
for its button to be hittable, checks that the next heading appears, and
presses once more only when the first press came too early and nothing moved.

### `CurfewUITestsLaunchTests.swift`

Contains launch smoke test assertions for foreground running state.

### `StateReviewTests.swift` and its extensions

Opens every demo state (`CURFEW_DEMO_FIXTURE=1`, `CURFEW_DEMO_SCENARIO=<token>`,
`CURFEW_DEMO_STATE=<state>`) in both appearances and window sizes, and checks
what the state says, what it offers and that its window fits the display. It
runs from its own `CurfewStateReview` test plan with `just review-states`, and
keeps no images.

The scenario tokens match `DemoScenario` raw values in
`Curfew/App/Demo/DemoFixture.swift`. Demo mode is Debug-only, seeds throwaway
stores (it never touches real settings or history), and turns auto-shutdown off. Only
the two `background-` scenarios arm enforcement.

### `SunriseInputTests.swift`

Answers the real Sunrise screen with keys and clicks while a system alert,
another app, Curfew's own main window or one of its own alerts competes for the keyboard, and leaves
it by holding Escape. It uses `CURFEW_DEMO_SCENARIO=background-sunrise`, which
keeps Sunrise's live hold on the keyboard; the other demo scenarios turn that
hold off. `CURFEW_SUNRISE_DELAY` sets how many seconds pass before Sunrise
opens, and `CURFEW_SUNRISE_ALERT` opens one of Curfew's own alerts `before` or
`during` it. Curfew closes itself four minutes later in case the test cannot.

Two more tests press Next before typing, and change desktop while Sunrise is up.
The second one uses a full-screen TextEdit window as the other desktop, and it
skips on a Mac that does not change desktop when TextEdit comes forward.

Each step keeps a screenshot, the windows on screen and the app in front, and
each test keeps Curfew's own input log. Holding a key needs permission to post
events, so those tests skip on a Mac that does not grant it to the test runner.

## Images

`just snapshot` renders views in-process for a quick look during development.
`just collateral <version>` makes the release stills and stories. See
[the capture guide](../Documentation/ui-capture-guide.md).

## Operational Note

- These tests launch real app UI and can interrupt desktop workflow.
- Prefer `CurfewTests` for normal development loops.
- Run UI tests as an explicit verification pass near release checkpoints.

## Running

```bash
xcodebuild test -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewUITests
```
