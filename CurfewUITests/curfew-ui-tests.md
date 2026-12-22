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
stores (it never touches real settings or history), and never arms enforcement,
so auto-shutdown can never fire.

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
