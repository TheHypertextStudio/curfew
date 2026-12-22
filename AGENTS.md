# Curfew Agent Operating Guide

This file defines how coding agents must operate in this repository.

## Repo topology

Curfew lives across three repositories. Boundaries here matter — most edits stay in **this** repo, but anything touching the cross-device wire format or the Cloudflare coordinator goes elsewhere.

- **`curfew`** (this repo) — the macOS app, the local `curfew-mcp` and `curfew-ctl` and `curfew-daemon` binaries, the license-issuer Cloudflare Worker (`web/worker/src/` + `web/worker/cloudflare.config.ts`), the landing site (`landing/`, with native hosting configuration in `landing/hosting/`), the release notes (`release-notes/<version>.md`), and the product-level Curfew Sync design (`Documentation/curfew-sync.md`).
- **`curfew-sync`** ([github.com/TheHypertextStudio/curfew-sync](https://github.com/TheHypertextStudio/curfew-sync)) — the Cloudflare-deployed Curfew Sync coordinator: Hono Worker, Durable Objects, D1, Better Auth, OAuth 2.1 MCP endpoint. Backend architecture lives in _that_ repo's `Documentation/ARCHITECTURE.md`.
- **`curfew-protocols`** ([github.com/TheHypertextStudio/curfew-protocols](https://github.com/TheHypertextStudio/curfew-protocols), GitHub Packages `@thehypertextstudio/curfew-protocols`) — versioned JSON Schemas for MCP tools, pending-request shapes, sync delta envelopes, and OAuth payloads. Consumed by both `curfew` (via SPM) and `curfew-sync` (via pnpm with GitHub Packages credentials). Tagged `0.0.x` releases only — no floating `main` references.

## Cross-repo changes

A change to a wire-format shape (MCP tool argument schemas, the `MCPPendingRequest` envelope, OAuth scope strings, sync deltas) is a **three-PR ceremony**, in this order:

1. **`curfew-protocols`** — edit schema, run `pnpm codegen`, contract tests, bump to the next `0.0.x` version, tag, and publish once to GitHub Packages.
2. **`curfew-sync`** — bump `@thehypertextstudio/curfew-protocols` in `package.json`, update consuming code, and deploy with GitHub Packages read credentials.
3. **`curfew`** (this repo) — bump the exact SPM tag in `Package.swift`, update consuming Swift code, and ship in the next macOS release.

Do not invent new shapes in this repo. If a shape needs to exist on the wire (anything the local app sends to or receives from a remote AI host or the coordinator), it goes through `curfew-protocols` first.

## Commit scopes

Commit messages use one of these scopes: `app`, `ci`, `docs`, `dx`, `enforcement`, `license`, `mcp`, `sync`, `ui`, or `widget`. They are registered under `commit_scopes` in `studio.yaml`, and the commit hook and CI reject any other scope.

## Project Context

Curfew is a production-focused macOS app that enforces end-of-day boundaries with escalating warnings, lockout behavior, and optional shutdown.

Primary code and docs locations:

- `Curfew/` app code (Swift/SwiftUI/AppKit + domain logic)
- `CurfewKit/` local Swift package: shared `CurfewKit` library + the CLI/MCP/daemon executables. `Curfew.xcodeproj` references it locally and links the `CurfewKit` library into the app, widget, and CLI tools (every consumer `import CurfewKit` — no dual-compilation)
- `CurfewKit/Sources/CurfewKit/` shared Swift library (Domain, Storage, Settings, MCP queue types)
- `CurfewKit/Sources/curfew-mcp/` local MCP server binary; consumes `@thehypertextstudio/curfew-protocols` via SPM
- `CurfewKit/Sources/curfew-ctl/` CLI
- `CurfewKit/Sources/curfew-daemon/` privileged helper
- `CurfewTests/` unit and behavior tests
- `CurfewUITests/` UI tests
- `Documentation/plan.md` product requirements
- `Documentation/curfew-sync.md` Curfew Sync product design (the coordinator's external contract — backend internals live in the `curfew-sync` repo)

## Non-Negotiable Rules

1. No production code changes without a failing test first.
2. No substantive change without documentation updates.
3. No completion claim without test/lint/build verification evidence.

If there is uncertainty, treat the change as substantive and apply full process.

## Standard Command Runbook (From Repo Root)

Use these defaults unless a maintainer explicitly instructs otherwise.

Project defaults:

- Project: `Curfew.xcodeproj`
- Scheme: `Curfew`
- Destination: `platform=macOS`

Curfew runs on the shared Studio pipeline from
`TheHypertextStudio/release-engineering` (its `docs/standard.md` is the source of
truth). `./run` is the launcher. It installs the pinned toolchain and runs the
same steps CI runs, with the shared SwiftFormat and SwiftLint configuration:

```bash
./run setup                   # pinned Xcode check, SwiftFormat, SwiftLint, Node, pnpm, dependencies and Git hooks
./run doctor                  # report tool versions and missing release credentials
./run check                   # conformance gate, lint, the CurfewTests plan and builds for every component
./run check --component app   # one component: app, kit, license, extension, website or tooling
./run build
./run acceptance              # the CurfewUITests plan, the website link check and Playwright
./run format                  # format the working files with the shared rules
./run format --check          # fail on unformatted files, as CI does
./run commits                 # check new commits against the commit policy
```

Never add a workflow, toolchain pin, lint or format configuration, Git hook, or a
release, signing or deployment script here. The conformance gate rejects them,
and the fix belongs in release-engineering. A test outside every component never
runs, so put repository tooling tests in `scripts/` as `*.test.mjs` or
`*.test.sh`, where the `tooling` component runs them.

Every push to `main` builds a signed candidate and ships it to the Sparkle beta
feed. The owner promotes a reviewed candidate with `./run release promote`, which
publishes the GitHub Release with `release-notes/<version>.md`, updates the cask
in `TheHypertextStudio/homebrew-tap` and deploys the production Sparkle feed.
`Documentation/RELEASE.md` describes each step and lists what the shared pipeline
does not cover yet.

Common test commands:

```bash
# single test method (replace placeholders)
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/<TestCase>/<testMethod>

# concrete examples from this repo
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/SchedulePolicyEngineTests
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/FeatureBehaviorTests
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -testPlan CurfewUITests -destination 'platform=macOS' -only-testing:CurfewUITests/CurfewUITests

# full unit tests
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests

# full UI tests (their own test plan; the default plan and CI run only CurfewTests)
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -testPlan CurfewUITests -destination 'platform=macOS'
```

Common build commands:

```bash
xcodebuild build -project Curfew.xcodeproj -scheme Curfew -configuration Debug -destination 'platform=macOS'
xcodebuild build -project Curfew.xcodeproj -scheme Curfew -configuration Release -destination 'platform=macOS'
```

Collateral and UI review (Debug-only demo fixture; never touches real
settings/history and never arms enforcement, so auto-shutdown can't fire):

```bash
just snapshot       # in-process NSWindow screenshots → build/screenshots/curfew-*.png (~4s, CI-safe, no perms)
just collateral 0.1.0   # release stills and stories from collateral/matrix.json → ~/Collateral (needs Screen Recording perm)
just review-states  # opens every demo state and checks it (takes over the desktop; use a spare Mac)

# launch a single surface by hand
CURFEW_DEMO_FIXTURE=1 CURFEW_DEMO_SCENARIO=lockout \
  build/Build/Products/Debug/Curfew.app/Contents/MacOS/Curfew
```

Scenarios live in `Curfew/App/Demo/DemoFixture.swift`. `just collateral` runs the
shared `hypertext collateral` command from `TheHypertextStudio/product-standards`
and is the only way to make release images; never add another capture script.
`Documentation/ui-capture-guide.md` explains how to add a screen.

Lint and format checks run inside `./run check` with the shared configuration
from release-engineering. Format with `./run format` and confirm with
`./run format --check`. To run only the app component's SwiftFormat lint,
SwiftLint strict, unit tests and build:

```bash
./run check --component app
```

## Mandatory TDD Workflow (Hard Gate)

Use red-green-refactor for all feature, bugfix, refactor, and behavior changes.

1. Red

- Add or update the smallest test that expresses the desired behavior.
- Run targeted tests and confirm the new/changed test fails for the expected reason.
- Command pattern:

```bash
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/<TestCase>/<testMethod>
```

2. Green

- Implement the minimum code required to pass the failing test.
- Re-run the same targeted tests until they pass.
- Command pattern:

```bash
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/<TestCase>/<testMethod>
```

3. Refactor

- Improve clarity/structure while preserving behavior.
- Keep all tests green throughout refactor work.
- After refactor, run at minimum:

```bash
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests
```

Hard prohibitions:

- No implementation-first coding.
- No retrofitting tests after code is already written.
- No marking work complete if the failing-first proof was skipped.

## Mandatory Documentation Workflow (Comprehensive Gate)

Every substantive change must leave docs accurate in the same change set.

Required updates:

- Add or update behavior notes, architecture notes, operational guidance, or release notes content under `Documentation/` when the change affects those areas.

Open or deferred work is tracked as Docket tasks, not in repository files.

Doc verification commands:

```bash
# confirm docs were touched in this change
git diff --name-only -- Documentation/

# review exact doc edits before completion claim
git diff -- Documentation/
```

Documentation content requirements for substantive work:

- What changed and why
- Behavioral impact and user-visible impact
- Operational/release impact
- Risk and rollback notes (if applicable)

## Mandatory Lint and Formatting Workflow (Hard Gate)

Lint and formatting are required before claiming completion.

Required tooling policy:

- `SwiftFormat` for formatting
- `SwiftLint` for lint checks

Execution expectations:

1. Format impacted code so it passes the shared SwiftFormat configuration.
2. Run lint checks.
3. Re-run tests after formatting/lint-driven changes.

Required execution order:

```bash
./run format
./run format --check
./run check
```

If lint/format tooling or config is missing:

- Do not silently skip.
- Explicitly report the missing setup as a blocker.
- Provide exact missing file/tool details and the commands attempted.
- Do not claim full completion until resolved or explicitly waived by a maintainer.

## Production-Ready macOS App Best Practices

Agents must preserve production readiness in all changes.

1. Reliability and State Safety

- Prefer deterministic state transitions and explicit edge-case handling.
- Preserve lockout/recovery correctness across app relaunches and system lifecycle events.
- Avoid hidden side effects in schedule/enforcement decisions.

2. Security and Privacy

- Respect least-privilege principles for entitlements and system capabilities.
- Avoid broad permissions unless required.
- Document any new permission, helper, or privileged behavior clearly.

3. Accessibility and UX Integrity

- Preserve VoiceOver compatibility where applicable.
- Respect Reduce Motion/Reduce Transparency behavior.
- Keep error states clear and actionable.

4. Performance and Responsiveness

- Avoid blocking main-thread work.
- Keep overlays/lockout UI responsive during warning and enforcement windows.
- Prevent unnecessary background churn.

5. Release and Distribution Quality

- Keep changes compatible with signed/notarized distribution goals.
- Highlight any change that can impact packaging, entitlement validation, startup behavior, or update paths.

## Verification Before Completion

A task is not complete until verification evidence is provided.

Minimum evidence to report:

1. Tests run

- Targeted tests for changed behavior
- Additional relevant suites (unit/UI as appropriate)
- Minimum commands to report:

```bash
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests/<TestCase>/<testMethod>
xcodebuild test -project Curfew.xcodeproj -scheme Curfew -destination 'platform=macOS' -only-testing:CurfewTests
```

2. Lint and formatting

- Formatter command outcome
- Lint command outcome
- Minimum commands to report:

```bash
./run check
```

3. Build status

- Build result for impacted target(s)
- Minimum command to report:

```bash
xcodebuild build -project Curfew.xcodeproj -scheme Curfew -configuration Debug -destination 'platform=macOS'
```

4. Gaps

- Explicit list of checks not run and why

## Change Classification Matrix

Substantive changes (full gate required):

- Feature additions or behavior changes
- Bug fixes
- Refactors affecting behavior or risk profile
- Schedule/enforcement/lockout/override logic changes
- Settings, persistence, migration, entitlement, or release-process changes
- Test strategy or test coverage model changes

Trivial changes (may use reduced process only when clearly safe):

- Typo-only copy edits with no behavior impact
- Comment-only edits
- Non-functional markdown formatting

If a change appears trivial but touches executable code, treat it as substantive.

## Handoff / PR Checklist

Include this in final handoff notes:

1. Failing test was added/observed first (or justified exception approved by maintainer).
2. Final tests pass.
3. Lint and format checks pass.
4. Documentation updated with exact files changed.
5. Risks, mitigations, and rollback notes listed where relevant.
6. Any remaining gaps/blockers clearly called out.

## Pull requests

A pull request exists to give other developers understanding. Write every description from
[the Studio's template](https://github.com/TheHypertextStudio/.github/blob/main/.github/pull_request_template.md),
which never appears in a clone, and match its depth to the size of the change.

## Agent Behavior Expectations

- Prefer small, reviewable diffs with clear intent.
- Align with existing architecture and naming conventions.
- Avoid introducing process exceptions without explicit maintainer approval.
- Never skip test, lint, or documentation gates due to time pressure.

## Worktree preparation

Run `./bootstrap worktree prepare` for a fresh worktree. Keep native shared
caches intact and keep `node_modules`, `.build`, DerivedData, and application
state local to the checkout. Use existing build and test commands after setup.
Do not replace the shared engine with another dependency installer or setup
framework.
