# Time-goal commitments

Reader: Curfew maintainers working on Docket-backed commitments and Curfew Sync.
Status: The plumbing ships in the app, and the feature stays hidden. No build
shows it unless a developer launches Curfew with `CURFEW_COMMITMENTS=1`.

## What a commitment is

A commitment is a recurring window with a Docket time goal attached, such as
"at least 90 minutes of tracked writing between 9:00 and 12:00 on weekdays".
The owner picks a weekly schedule in a time zone, a minimum or maximum, a Docket
category (or all tracked time), whether manual time counts, and which apps the
window blocks or allows on this Mac. The owner also decides whether
restrictions stay on when Curfew cannot read Docket.

Nothing enforces a commitment yet. The Settings page says so on every draft
("Draft · Not enforcing"), and the share confirmation says that this Mac will
check Docket but will not block apps.

## How the pieces fit

The Mac connects to Docket with its own OAuth grant, separate from the browser
policy grant, with the `time:progress` and `offline_access` scopes. The owner
saves drafts on this Mac. Sharing a window reserves one occurrence with fixed
occurrence and condition IDs and a fixed verifier device (this Mac). Curfew
then queues an encrypted `CommitmentDeviceOffer` for the selected enrolled
devices. Before it queues anything, Curfew rechecks the full authenticated
enrollment list, and a changed key, epoch, protocol version or device set
cancels the share.

While the window is active, the verifier checks Docket from the `commitments`
account-sync channel, which runs every 15 seconds. A successful check holds for
five minutes and a failed check retries after one minute. A result that waits
behind an unacknowledged older one retries on the next 15-second pass. The verifier turns each reading into a
`CommitmentConditionResult` bound to that occurrence and policy version. When
Docket fails or returns unusable progress, the verifier queues an `unavailable`
result so other devices can apply their configured fallback. Cancellation and
withdrawn authorization queue nothing.

Every offer and result goes through one ordered, per-writer encrypted record
outbox in the `policy` namespace. The outbox keeps one coordinator record per
condition with consecutive versions. It never replaces a pending record with a
newer one, so an older unacknowledged result is delivered first. Account sync
posts each entry to `/sync/records` and acknowledges it only after the
coordinator returns that exact record. After a lost response, sync reads the
records back and matches the stored one.

```mermaid
sequenceDiagram
    participant Owner
    participant Settings as Commitments settings
    participant Store as Occurrence store
    participant Sync as Account sync (commitments channel)
    participant Docket
    participant Outbox as Encrypted record outbox
    participant Coordinator as Curfew Sync /sync/records
    Owner->>Settings: Share window
    Settings->>Store: Reserve occurrence, verifier = this Mac
    Settings->>Outbox: Queue encrypted CommitmentDeviceOffer
    loop Every 5 min while the window is active
        Sync->>Docket: Read time-goal progress
        Docket-->>Sync: Progress or failure
        Sync->>Outbox: Queue CommitmentConditionResult
    end
    Sync->>Coordinator: POST next record in counter order
    Coordinator-->>Sync: Exact accepted record
    Sync->>Outbox: Acknowledge entry
```

## Wire format

The offer, occurrence and condition result shapes come from
`@thehypertextstudio/curfew-protocols` 0.0.14 through 0.0.16
(`schemas/commitment.json`), which this app already pins. The coordinator
stores them as opaque end-to-end encrypted `policy` records through the
existing `/sync/records` route, so Curfew Sync needs no change to accept them.
The app invents no new wire shapes.

## What is not done

These pieces are tracked in Docket, not here: enforcing a commitment on this
Mac and on other devices, applying received offers and results, choosing
individual devices with their names, preparing future recurring windows,
withdrawing or editing a shared window, reconciling queued results after a
rule changes, recovering writer counters after an account restore, paginating
record reads, and retention for saved occurrences.

## Release and rollback

Because the flag is off in every build, users see no change and the app
performs no Docket or commitment work unless someone opted in and shared a
window. A developer who opted in can turn the page off by relaunching without
`CURFEW_COMMITMENTS`. Already queued records still publish, since the outbox
is shared with account sync. To roll back fully, revert the commitment
commits. The drafts, occurrences and outbox files under Application Support
are only read by this code, so leaving them behind is harmless.
