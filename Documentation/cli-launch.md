# CLI launch contract

This document is for the Curfew maintainer who keeps the CLI's command contract. The contract below was the bar for removing the beta label, and every change to the CLI must keep meeting it.

The CLI is no longer labeled beta. The command help, the user guide, the website, the README, and Settings dropped the label together once every command had help, examples, and error codes that match its behavior.

## Required behavior

Read commands must distinguish unavailable state, empty results, and read failures. JSON mode must always produce valid JSON on success, including empty arrays. Failures must use stderr and a nonzero exit code. Unknown live status must remain unknown when the app has no fresh observation.

Budget counts must use the app's persisted runtime grant counters and configured reset weekday. A Wednesday reset must include a grant made the previous Thursday when queried the following Monday. Editing the reset weekday must preserve consumed uses until the new boundary passes. Missing or unreadable runtime authority must never become a full remaining budget.

Schedule inspection must expose saved rules, automatic-schedule consent, hours-based triggers, and pending changes in plain text and JSON. `schedule show` and `schedule` must both work. `schedule set` edits time-based rules for one or more weekdays directly, without the app's consent sheet. It builds on any pending change, previews the result, asks for confirmation in a terminal, and accepts `--yes` for scripts. It writes the same compare-and-swap schedule record the app uses, so the shared cooldowns still decide when the edit takes effect. The running app adopts the write on its next tick and records it in the audit log as a CLI change. A concurrent write fails with `state.changed` and exit status 75 instead of overwriting the other edit. MCP `curfew.set_schedule` requests still go through the approval policy and also build on the pending change.

Extension requests must use the existing request queue. A request lookup command must expose pending, approved, denied, and missing records without claiming that queue acceptance granted access. Existing protocol shapes remain unchanged.

Override grants require the app's cooldown, reason, and hold confirmation. The legacy CLI command must fail immediately with instructions to use the app. It must not enqueue a request that the app will reject.

Activity must support the documented `--days` option. Reflection exports must validate their date range. Audit reading must expose recorded events without changing them. Protected-work commands need structured output for wrappers that renew and release claims.

Emergency release must preserve current lockout semantics. Revocation must report persistence failures. Dry run must take precedence over every mutation, including revocation. Tests must use temporary stores and injected shutdown cancellation; automated verification must never cancel a real shutdown or alter live enforcement.

## Delivery and verification

Add each regression before its implementation and observe the expected failure. Exercise command parsing, output, exit codes, empty/corrupt stores, custom reset days, disabled schedules, request outcomes, and emergency-release failures. Update the README, website examples, and user guide with actual supported commands.

Run SwiftFormat, strict SwiftLint, package tests, native unit tests, and a Debug build with bounded concurrency. Review rendered website and guide disclosures and CLI help. Installed signed-artifact status parity and emergency recovery need isolated acceptance before general availability.

The app's existing approval boundary is retained because granting overrides through a shell would bypass required confirmation. Adding new wire shapes or weakening approval is rejected. Revisit this decision only with an explicit product change to override policy.

## Open evidence

The user-documentation suite now fails if the README, the user guide, the website, or the CLI documents label the command line beta, and the CLI package tests fail if any command's help does. Installed signed-artifact acceptance still runs per release, and source changes do not establish website publication or release readiness.

## Approval sequence

This sequence diagram shows how a CLI request reaches the existing approval policy. Stable request IDs allow a script to repeat submission without adding another request. Result lookup can report a pending decision or a record that was already pruned.

```mermaid
sequenceDiagram
    participant CLI as curfew-ctl
    participant Queue as Shared request queue
    participant App as Curfew app
    actor User
    CLI->>Queue: Submit action with stable request ID
    App->>Queue: Read pending requests
    App->>User: Ask for approval when policy requires it
    User->>App: Approve or deny
    App->>Queue: Record outcome
    CLI->>Queue: Look up request ID
    Queue-->>CLI: Pending, approved, denied, or not found
```

Override requests do not enter this sequence. The CLI directs the user to the app's override confirmation flow.

Protected-work output, concurrency, and emergency recovery are specified in [cli-work-recovery.md](cli-work-recovery.md). Shared package authentication setup and CI behavior are specified in [github-packages-setup.md](github-packages-setup.md).
