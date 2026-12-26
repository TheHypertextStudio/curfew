# Curfew Sync

## Curfew Sync

**Description:** A cloud coordinator that lets a single user gate access across all of their devices, with a remote MCP endpoint authorized via OAuth 2.1 so external AI hosts (Claude Desktop, ChatGPT, Cursor, web-based assistants) can reach Curfew's tools without running locally on the user's Mac.

Curfew Sync is optional. An account-free device keeps its local schedule, signed
offline license, alarm callbacks, and fixed scheduled release. Once a device
enrolls in a Curfew Account, Curfew Sync becomes the only cross-device writer
and the app disables competing CloudKit writes. The local MCP server remains
available for tools that run on the Mac. The remote MCP endpoint exposes only
the account metadata and bounded control tools defined by
`curfew-protocols`.

Sync is not an admin, parent, manager, or MDM product. One person owns an
account and every enrolled device. Curfew does not provide a path for one
account to control another person's device.

The macOS app starts account OAuth with `ASWebAuthenticationSession`. macOS may
open that session in a different browser profile from the one that stores the
user's passkey, so Settings keeps the exact authorization URL visible for
copying while the session is active. PKCE and a one-time state value protect the
pending transaction when that same URL is completed in the correct profile;
Curfew clears it as soon as authorization finishes, before device enrollment.
A callback launched by that ordinary tab is routed back into the pending native
transaction only when its Hypertext-owned claimed HTTPS origin, callback path,
and one-time state match exactly. AuthenticationServices uses the domain's
`webcredentials` association, while the same narrowly scoped universal link
may return another browser profile to the signed Curfew app. If the browser
instead renders the callback as a page, a user-clicked link may pass its code
and state through Curfew's already registered, environment-specific URL scheme
at `account-oauth/callback`. The app accepts this continuation only while the
original state and in-memory PKCE verifier are pending, then maps it back to
the canonical HTTPS callback. The scheme itself is never first-party identity;
another scheme handler could deny completion or see a code but cannot redeem
it without the verifier. The separate `docket-oauth/callback` path is unchanged.
If the user copies the link, Curfew also removes it from
the pasteboard when the attempt ends, unless the user has copied something else
in the meantime. Settings then reports that it is connecting the Mac instead of
continuing to claim that browser sign-in or 2FA is still pending.

### Goals and non-goals

**Goals:**

- Coordinate schedule, budgets, pending requests, and lockout state across all of a user's devices, including devices on different Apple IDs.
- Expose a remote MCP endpoint authorized via OAuth 2.1 so AI hosts that don't run locally can read status, lock one or all opted-in devices, and request a temporary unlock (or use a narrow, owner-created direct-unlock authorization).
- Preserve Curfew's offline-first behavior: every device must continue enforcing locally with the last synced schedule when the coordinator is unreachable.
- Make account sync canonical when enabled so CloudKit and Curfew Sync never
  race to write the same setting.

**Non-goals (explicit, because the abuse surface is real):**

- No admin, parent, or manager role. The account model is single-user. Anything that lets account A control device B for a different person is out of scope and not a future feature of this design.
- No second-party enforcement. Sync does not let a third party (employer, partner, clinician) install enforcement on someone else's device.
- No MDM-style hardening. Sync does not resist uninstall, profile removal, or local "release me" actions. _Uninstall is a user right, not a bypass_ — the same principle applies to exiting Sync.
- No anti-bypass features beyond the existing 24h cooldown on weakening schedule changes that `SchedulePolicyEngine` already enforces locally.

### Architecture

Three components:

- **Coordinator service.** HTTPS API hosted by Hypertext Studio. Holds the user's account, device registry, encrypted schedule / budget / activity blobs, and pending MCP write requests. Publishes deltas to enrolled devices via long-poll or push.
- **Per-device agent.** Lives inside the existing Curfew app (no new process). Subscribes to coordinator deltas, applies them locally subject to the anti-bypass asymmetry, and posts local state changes upstream. Retains _all_ enforcement authority — see invariant below.
- **Remote MCP endpoint.** Exposed by the coordinator at a public URL. AI hosts authenticate via OAuth 2.1, then call MCP tools that read or queue writes through the coordinator. Reads return current state; writes land in the same pending-request queue the device already processes for F9.

**Topology:**

```
  AI host (Claude Desktop, web, etc.)
        │  OAuth 2.1 + PKCE
        ▼
  Coordinator (curfew-sync.hypertext.studio)  ◀────── Curfew app on Mac A
        │                                Curfew app on Mac B
        │  encrypted deltas              Curfew app on iPhone (future)
        ▼
  Per-device agent → local policy and wake deadline → device lockout
```

**Invariant:** Every device evaluates policy locally. An account wake campaign
can release the session-start gate after a signed terminal wake status or an
authorized time-bounded override. Every selected device can compute the same
final deadline, so a partitioned Mac releases at that deadline instead of
remaining locked forever.

### Sync model

The coordinator holds:

- **Schedule** — the same weekly schedule shape F13 already syncs, but account-scoped instead of Apple-ID-scoped.
- **Budgets** — extension and override counters, weekly reset window.
- **Remote unlock requests** — reason-bearing requests with explicit device
  targets, 5–60 minute bounds, approval state, and audit history.
- **Device registry** — one entry per enrolled device with public signing and
  encryption keys, key epoch, revocation state, and privacy-minimal wake status.

Encrypted records use optimistic versions and per-device writer counters. A
stale writer receives a conflict and rebases after decrypting the current
record. The coordinator never merges ciphertext.

Time-goal commitment offers and Docket results travel as encrypted `policy`
records through the same route. A Mac publishes them from one ordered outbox
and acknowledges each only after the coordinator returns that exact record.
[Time-goal commitments](commitments.md) describes the flow, which stays hidden
behind a feature flag until commitments enforce.

Checkpoint answers travel as encrypted `checkpoint_entries` records. The Mac's
morning and evening reflections are two built-in checkpoints with fixed ids, so
every Mac recognizes them. Each account read reports the entries the account
holds. The Mac then does three things:

1. It adds a reflection made on another Mac to its own reflection store.
2. It saves an entry from a phone checkpoint in `synced-checkpoints.json`, and
   the Journal shows the answers under that day.
3. It uploads each of its own reflections that the account lacks, with at most ten
   waiting in the outbox at once.

A new reflection also uploads as soon as the person saves it. The Mac compares
state instead of relying on the queue, so reflections from before sign-in sync
too. Received entries follow the same 400-day retention as local reflections.
The Mac does not upload its question lists, because no other platform has a
matching start-of-day or bedtime trigger.

**One morning unlock opens every device.** When a person answers the Mac's
Sunrise gate, or leaves it, the Mac seals a wake outcome as an encrypted
`campaigns` record and sends it at once. Curfew for Android writes and reads the
same record. A device that receives one closes its own morning gate or stops its
alarm, and does not send it on.

The coordinator names the changed namespace in its socket notification, so the
Mac reads `campaigns` changes straight away instead of waiting out the usual ten
seconds. A Mac that was asleep or offline catches up on its next account read. An
unlock made offline waits in the outbox.

The coordinator takes a Mac's records only in the order the Mac sealed them, so
an unlock can't pass a record that already waits. That is why the Mac queues at
most ten reflections and ten early unlocks at once, and adds the next ones after
an account read. A reflection or early unlock the coordinator refuses leaves the
outbox, and the Mac offers it again after the next connection.

**Newer record kinds are skipped.** A newer app on another device can store a
kind of record this Mac doesn't know. The Mac leaves it out and reads the rest.
A malformed record of a known kind still fails the read.

A release counts on the Mac only when an enrolled device signed it, it is from
the current day, it is not more than two minutes ahead of the Mac's clock, and
it was made after the last scheduled night began. It opens the morning only: the
night lock keeps its own end, and the gate then stays away.

**The unlock also travels over the local network.** With no internet, devices on
the same Wi-Fi or Ethernet network pass the same sealed record to each other. The
format, port and timing are in the
[nearby unlock specification](https://github.com/TheHypertextStudio/curfew-protocols/blob/main/docs/nearby-unlock.md),
and `NearbyUnlockTests` checks this Mac against the samples Android uses.

- Every packet is encrypted with the account key and has the same size. The Mac
  sends them from the end of the night for at least two hours, and for as long as
  the morning screen is up, whether or not anyone has unlocked anything. The
  network doesn't show whose devices these are or when a person woke up.
- A record heard this way counts by the same rules as one from the service. The
  Mac asks the service for the current device list first. It uses the list it last
  saved only when the service can't be reached, and only for seven days.
- A device removed from the account while this Mac is offline therefore counts
  until the Mac is online again or the saved list is seven days old.
- macOS asks once whether Curfew may use the local network. Curfew first uses it
  when no lock or morning screen is up, so the question can be answered. If it is
  refused, Settings > Account shows a row that opens System Settings.
- It doesn't work across different networks, or on guest networks that keep
  devices apart. The internet path is unchanged.

**Anti-bypass asymmetry (applied to sync):** schedule and budget deltas from the coordinator pass through the same `SchedulePolicyEngine` classification that already gates local edits.

- _Strengthening_ deltas (earlier lock, fewer overrides, more day-on days) apply immediately on each device.
- _Weakening_ deltas (later lock, more overrides, added day-off) wait out the existing 24h cooldown on the device they apply to. The cooldown is enforced locally, so a hostile coordinator cannot shorten it.
- _No-change_ deltas no-op.

This means a compromised coordinator cannot push a "lock window shrinks to zero" update and have it take effect; it must wait 24h on each device, and during that window the user has time to notice and pull the local emergency release.

### Account and device enrollment

- **Authentication:** User-verified passkeys are the default account creation
  and sign-in method. Sign in with Apple appears only when its isolated Curfew
  provider credentials are configured. An Apple callback establishes AAL1 and
  remains restricted until the user completes TOTP or consumes a one-time
  backup code. Every account must confirm server-side recovery codes before it
  can grant remote-control scopes. Curfew has no password accounts.
- **Linking:** Curfew disables implicit same-email linking. The user must sign
  in through an existing method, complete fresh 2FA, and approve the new
  provider. Settings prevents removal of the last sign-in method.
- **Encryption:** The first device creates a random 256-bit account root key
  and a separate random 256-bit Curfew Recovery Key. HKDF-SHA256 and
  AES-256-GCM protect the recovery envelope. HPKE envelopes distribute the
  root key to enrolled device encryption keys.
- **First-device completion:** After browser authorization returns, the Mac
  registers its keys and displays the Curfew Recovery Key before sending the
  encrypted recovery envelope. The user can copy the key (with a one-minute
  clipboard timeout if unchanged) or save it as an owner-readable plaintext
  file through the macOS save dialog; the file must be kept private. Neither
  action automatically confirms storage. Selecting “I saved the Recovery Key”
  persists that transition, uploads the envelope, and only then marks the account ready.
  Showing the key keeps the receipt-backed checkpoint intact; replacing that
  checkpoint with a simpler display record would lose the upload envelope and
  prevent confirmation from ever completing.
  A relaunch or network failure resumes the exact unfinished step without
  repeating passkey sign-in. This includes a failure before the first device
  registration: Curfew retains the authorized connection state, reuses the
  current OAuth credentials in Keychain, and refreshes an expired access token
  when registration is retried. A missing or server-rejected credential
  instead offers a new sign-in, without erasing any later registration or
  recovery checkpoint. After keys or a registration receipt have been saved,
  a fresh sign-in is staged separately. Curfew checks the new token's account
  with the account server before replacing credentials or resuming the same
  device and Recovery Key. A different account cannot take over the saved Mac;
  a legacy pre-receipt checkpoint with no account identity requires support
  rather than guessing. If the user enters an incorrect Recovery Key,
  the recovery form stays available for another attempt. If the coordinator
  already has a different recovery envelope, Curfew discards the newly generated
  key but preserves the registration receipt in an existing-key checkpoint.
  A rejected refresh during restoration then offers identity-bound sign-in
  before another Recovery Key attempt. Relaunch preserves this checkpoint;
  clearing it would strand the user or permit an unintended account switch.
  If the browser does not return the HTTPS callback to Curfew, the waiting
  Settings panel offers Cancel sign-in and lets the user retry without
  quitting. Cancellation also stops an in-flight token exchange, discards any
  newly saved grant if authorization finished just before Cancel, and treats
  the pending authorization as cancelled rather than treating the browser
  sign-in as a connected Mac.
- **Recovery:** Better Auth backup codes recover sign-in only. Decrypting
  account content after all enrolled keys are lost requires fresh AAL2 and the
  Curfew Recovery Key.
- **Native proof:** Device enrollment and every device, sync, and wake request
  bind the resource-scoped OAuth token, method, URL, body digest, server nonce,
  and one-time JTI to the enrolled ES256 signing key.
- **Privacy:** Enrollment carries device identifiers and public keys. Device
  names, platform, and presentation metadata remain inside encrypted account
  settings.

### Remote MCP endpoint (OAuth 2.1)

This is the AI-control surface — the reason Sync exists beyond F13. Its wire
authority is the exact `@thehypertextstudio/curfew-protocols@0.0.11` release.

- **Transport:** Streamable HTTP and discovery per MCP `2026-07-28`, exposed at
  `https://curfew-sync.hypertext.studio/mcp` with an MCP App resource for status
  and strengthening-only controls.
- **Authorization:** OAuth 2.1 Authorization Code with mandatory PKCE through
  Better Auth's `mcp()` plugin, which configures its OAuth provider rather than
  requiring a second `oauthProvider()` mount. Access tokens are short-lived and
  resource-bound; refresh tokens rotate. CIMD accepts standards-compliant
  public HTTPS client metadata, including
  third-party AI hosts, through a no-redirect, bounded, SSRF-constrained fetch.
- **Scope categories.** Granted per-scope, not all-or-nothing. Read scopes cover
  devices, entitlements, wake state, and unlock-request state. The distinct
  `curfew:lock:device` scope authorizes exactly one opted-in device per tool call;
  only `curfew:lock:all` authorizes coordinator-side fan-out across every opted-in
  device. Neither lock scope authorizes an unlock or weaker schedule. Direct
  unlock of one device requires `curfew:unlock:request` and
  `curfew:unlock:device`; all-device unlock instead requires
  `curfew:unlock:request` and `curfew:unlock:all`. Direct release additionally
  requires `curfew:unlock:direct`, plus
  a separate owner-created authorization bounded to the exact OAuth client,
  devices, duration, and expiry.
- **Tool surface.** The generated registry contains exactly `list_devices`,
  `list_entitlements`, `get_wake_status`, `request_remote_unlock`,
  `request_remote_unlock_all`, `get_remote_unlock_request`,
  `list_pending_remote_unlock_requests`, `cancel_remote_unlock`,
  `get_remote_lock_command`, `curfew.lock.device`, and
  `curfew.lock.all`. The two lock tools advertise destructive/idempotent hints.
  The MCP App confirms each lock, follows the resulting command receipts, and
  offers approval-required one/all-device temporary unlock requests without
  presenting a pending request or web approval as an applied unlock. It can
  recover its own pending unlock IDs from the coordinator after a host remount,
  even when browser storage is unavailable; other clients' requests stay hidden.
- **Revocation.** The Curfew app exposes a "Connected AI tools" panel listing every OAuth client with active tokens. Per-client revoke is one tap and takes effect on the next request the host makes; the coordinator's token cache is invalidated immediately.

Access tokens last 15 minutes. Rotating refresh tokens last 30 days. Tokens are
resource-bound, use PKCE, and remain subject to consent and live revocation.

### Authorization and consent

OAuth grants transport authority. Operations that could loosen Curfew remain a
separate, on-device decision. A fixed remote lock is different: the explicit lock
scope plus the MCP App confirmation authorizes a strengthening-only command so it
can work while the user is away from the Mac.

- A remote unlock `tools/call` enqueues a pending request via the coordinator,
  exactly like F9's local write tools enqueue through `MCPRequestQueue`. The
  coordinator does not approve that request itself unless the owner previously
  created a still-valid direct-release authorization for that client and the
  call carries both unlock scopes. A direct release suspends Curfew's overlay
  and its daemon shutdown enforcement; it does not unlock the macOS login
  screen, supply credentials, or bypass FileVault.
- The Mac polls the proof-bound active-override endpoint on an independent
  15-second cadence. A
  valid targeted override temporarily suspends scheduled, wake-campaign, and
  daemon-issued remote lock deadlines without deleting the original deadline,
  so enforcement resumes when the override expires. The app mirrors the exact
  coordinator expiry into a separately signed daemon release record, keeping
  it independent from the user's emergency break-glass release even if the app
  quits or crashes. The daemon validates that record as a signed, bounded
  coordinator grant rather than requiring it to postdate the lockout: a grant
  that was already active when a later lock begins remains effective until its
  exact expiry. The native decoder accepts the protocol's whole-second and
  1-to-9-digit fractional UTC timestamps, including JavaScript `toISOString()`
  values emitted by the coordinator. An authenticated 404 means
  no override is active and clears the cached release immediately, making
  cancellation and grant revocation effective on the next poll. That revocation
  loop is independent from result publication and wake-status polling, so an
  unrelated slow or failed sync operation cannot extend a cached grant. Token
  refresh is keyed to the rejected access-token generation, so staggered 401s
  from the two polling loops reuse the newly rotated credentials rather than
  rotating the refresh token twice.
- A remote lock is signed for one device at a time, or deterministically fanned
  out under the all-device scope. The daemon accepts it only for its enrolled
  account/device and only when the signed status version and schedule digest
  equal the Mac's last locally recorded status publication.
- The app stages opaque signed envelopes. The root daemon performs verification,
  replay protection, eligibility comparison, and atomic deadline/result commit.
  Cross-privilege inbox and result files live under root-owned Application Support
  and are accessed with no-follow, directory-relative filesystem operations.
- The approval prompt appears on whichever enrolled device the user is currently active on, picked using the same active-device heuristic F15 already uses (most recent input within 120 s). If no device is active, the request waits and surfaces a notification on every enrolled device.
- The user's existing AI consent policy (`AIConsentPolicy` — auto-approve / ask-each-time / always-deny) is consulted locally. The coordinator never overrides it.
- **Audit log.** Every server-driven device action — every remote MCP tool call that resulted in a state change, every consent prompt, every approval or denial — is visible in the in-app activity log with the OAuth client name, the originating device (if known), and a timestamp. The audit log identifies the client and action so the user can review remote changes.

### Failure modes

- **Coordinator unreachable.** The device honors its last decrypted policy.
  During a wake campaign, it keeps the session-start gate until a valid terminal
  update arrives or the deterministic campaign deadline passes.
- **Network partition.** Same as coordinator unreachable. Deltas queued upstream from the partitioned device are sent on reconnect; deltas the device missed are applied in `modifiedAt` order on reconnect, subject to the anti-bypass asymmetry.
- **Clock skew.** All timestamps are coordinator-issued for cross-device ordering. Device-local enforcement (warning escalations, lock windows) continues to use device-local time so clock-skew doesn't open or close lock windows incorrectly.
- **Rate limits.** The coordinator rate-limits per-account and per-OAuth-client (a misbehaving AI host shouldn't be able to drain a week's override budget in 50 ms). Limits are communicated via standard `Retry-After`; hosts back off.

### Local emergency release

Every device retains a local _"Release me from Sync"_ action that operates without coordinator approval. This lets the user remove the account binding even when the coordinator is unavailable or the account is compromised. The action follows these steps:

- The action is reachable in Settings → Account without coordinator participation.
- Invoking it kicks off a local cooldown (24h default; 72h is the longest the user can opt into). The cooldown is enforced device-locally; the coordinator can refuse to _strengthen_ during the cooldown but cannot extend it, shorten it, or block release at the end.
- When the cooldown elapses, the device removes its account binding locally, falls back to the standalone schedule it had before enrollment, and the next coordinator delta is rejected.

This protects against two distinct threats: account compromise leading to indefinite remote lockout, and real-world coercion (a user must always be able to walk away from their account on their own device).

### UX notes

- **Settings → Account** is the entry point. It opens browser OAuth,
  completes 2FA, enrolls device keys, and requires the user to save or enter
  the separate Curfew Recovery Key before sync starts. The native authorization
  session is non-ephemeral so the user's existing account and passkey provider
  remain available; Curfew does not create an isolated sign-in context that
  loses those credentials. The macOS app registers
  `studio.hypertext.curfew://oauth/callback` with Launch Services in both Debug
  and Release, allowing the system authorization session to return control to
  the initiating Curfew process. The authorization UI is anchored to the exact
  Settings window where enrollment began; Curfew retains that window for the
  session lifetime and fails enrollment before launch when no window is
  attached, rather than guessing an unrelated window or waiting indefinitely.
  Enrollment is single-flight at both the Settings controller and native
  authorization service, so repeated activation cannot replace an in-progress
  system session or orphan its completion. A cross-browser handoff requires a
  deliberate click on the coordinator's callback page and the exact pending
  state; it cannot restart enrollment or skip the Recovery Key step. Shipping
  this source change requires a signed-app/browser proof because a headless
  test cannot verify Launch Services or the user's browser profile. Rollback
  uses the previous signed app and query-free server retry page, preserving
  enrollment and account keys.
- **Staging proof.** The Dev app's Debug configuration binds the app, OAuth
  exchanges, sync transport, account portal, MCP resource, and embedded daemon
  JWKS trust to the three `curfew-*-staging.hypertext.studio` hosts and selects an isolated
  account-encryption Keychain service. It is restricted to Curfew's Debug
  identity, separate development LaunchDaemon label, and separate user/root
  storage paths. Release rejects the staging flag and selects production;
  runtime environment variables cannot redirect a shipped helper to an
  arbitrary command signer.
- **Devices panel.** Lists all enrolled devices with last-seen time, active-state pill from F15, and a per-device "Remove" action.
- **Connected AI tools panel.** Lists every OAuth client (one row per token grant), with the granted scopes, last-used timestamp, and a "Revoke" button. New connections appear here within seconds of the OAuth flow completing.
- **Sync status indicator.** Replaces F13's status string when Sync is enabled: _"Synced across 2 devices · 1 AI tool connected"_. Offline state: _"Sync offline — last synced 14 min ago"_.
- **Remote-driven control surface.** When a remote MCP call locks the current device, Curfew enters its standard lockout and records the originating client in the activity log. A remote unlock request remains a separate, explicit approval flow; remote MCP cannot change the schedule or silently extend time.
- **Emergency release UI.** A dedicated screen with the cooldown clearly visible: _"This device will exit Curfew Sync in 23h 47m. The coordinator cannot stop or extend this."_ The user can cancel during the cooldown; cancellation is also local.

### Security & Privacy

Curfew Sync is opt-in. When disabled, the offline-first defaults in `PRIVACY.md` apply unchanged.

When enabled, user content is end-to-end encrypted with user-held keys. The
coordinator stores schedule, callback, campaign, and account-setting payloads
as ciphertext. A random account root key protects namespace keys. Authentication
credentials never derive this root key.

The coordinator can see identities, entitlements, public device keys and
revocation state, ciphertext headers and timing, routing handles, OAuth and MCP
grants, and remote-unlock audits. The application does not retain request IP
addresses. The coordinator cannot see schedules, callback secrets, campaign
content, or account-wide settings.

**Threat model summary:**

- _Account compromise_ → mitigated by mandatory AAL2, separate E2EE recovery,
  per-device keys, revocation, and local deadline enforcement.
- _Server compromise_ → mitigated by E2E encryption; the server's worst-case disclosure is metadata.
- _Coercion_ → mitigated by local emergency release and the single-user-only account model.
- _Operator subpoena_ → mitigated by E2E encryption; Hypertext Studio cannot produce plaintext it does not have.
- _Hostile AI host_ → mitigated by per-scope OAuth grants, per-tool on-device consent, per-client rate limits, and one-tap revoke.

**Single-user only.** Restated here because it's the single biggest stalkerware-prevention decision in the design. Any future "family" or "team" surface must be a separate product with its own design doc and its own threat model — not a flag on this one.

See `PRIVACY.md` for the offline-first defaults; this section describes only what changes when Sync is enabled.

### Remaining release gates

- Complete live Apple and Google operator flows against the isolated Curfew
  Better Auth deployment.
- Prove token refresh and revocation, new-device recovery, epoch rotation, and
  account deletion against staging.
- Prove the seven cross-platform wake and remote-unlock scenarios before a
  production rollout.
