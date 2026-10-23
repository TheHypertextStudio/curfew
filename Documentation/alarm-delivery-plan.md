# Deliver Curfew's alarm before connecting the device network

Reader: Willie and the Curfew product, Android, macOS, Sync, and protocol maintainers.
Action: Deliver and accept Priority 1 on one Android phone, then deliver Priority 1b across the owner's enrolled devices.
Date: October 19, 2026.
Status: Codex saved and read back the Docket scope through the reconnected connector on October 19, 2026. Neither project is accepted as implemented. The initiative is proposed, both projects are planned, and all eight feature tasks are in backlog. Dates and assignments remain unset.

The [Curfew Android initiative](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/initiatives/01M5AXW5ZZAE144JGFH5TJ0FYF) contains [P1](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/projects/01M5AXW727EJSE5FM2H8WXJRWS) and [P1b](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/projects/01M5AXW8DZZCX2TBHS59WV6EBE). The [planning canvas](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/plans/01M5AXRTZTXYHT004TZ7C8TF5H) records the eight dependency edges, including P1 blocking P1b. Every item uses its matching saved template and identifies Codex as the planning author.

The wake capability is named **Sunrise**. This document scopes Sunrise P1 and P1b. The [Android MVP contract](./android-mvp.md) also requires **Curfew** bedtime lockout. Sunrise alone does not complete the MVP.

## Decision and motivation

Curfew's morning alarm must make it hard for a person to remain asleep after the time they chose. A reminder that can be dismissed half-asleep does not meet that purpose. The phone must keep attempting to wake the person until a configured authority confirms release or an explicitly authorized recovery action applies. Running out of attempts, losing internet, or failing to reach a verifier does not establish success.

The user chooses a one-night alarm or a normal repeating schedule. Ordinary setup should show the time, recurrence, release condition, and armed state. The product must not ask the person to manage campaigns, transport policies, or device topology every night. An alarm occurrence is one scheduled wake event. Its identity must remain stable across app recovery and must distinguish it from yesterday's or tomorrow's alarm.

Android provides the wake device. The Mac provides the work boundary and, when the owner enables the connected morning routine, a wake gate. A wake gate is a restriction that requires valid morning release proof. It is distinct from an ordinary scheduled lockout, which continues to follow its saved lock and unlock times. Connecting the morning routine must not grant permission to override unrelated evening restrictions.

The delivery order is deliberate. First make one phone's alarm useful from setup through ringing, release, and recovery. Then extend the same accepted wake occurrence to other Curfew devices. Building enrollment, multi-device selection, or a new account platform first would delay the behavior the owner needs to use every morning. Adding network coordination before establishing local correctness would also make failures harder to identify.

The first accepted release path will reuse the existing authenticated HTTPS callback. A trusted person or integration can operate the verifier. This makes release functional without first building Curfew's own keyholder portal. The phone must validate the response for the current occurrence. A local dismiss button or an unverified checkbox is not a substitute. Richer first-party delegation can follow without changing the alarm's core contract.

An offline phone can still start and repeat its saved alarm. It cannot obtain a new approval from an unreachable external verifier. It must continue ringing rather than invent success. After the phone has valid release authority, Priority 1b can convey that authority to another device through synchronization or a short offline code. The code transfers an approval; it does not determine whether the person is awake or make an unreachable webhook available.

All enrolled Curfew devices participate by default in the owner's connected wake routine. The product retains explicit exclusions. Newly enrolled devices must explain that they join the routine, and enrollment during an active occurrence must not impose an undisclosed immediate restriction. Participation does not mean identical behavior: the phone rings, and an eligible Mac enforces its wake gate. Each device reports what it actually applied.

Accountability calls, a full keyholder portal, additional wake-proof methods, and a public marketing launch are later work. They must not gate the first usable alarm or its first device-network connection. Neither phase promises resistance to force-stop, uninstall, power-off, permission revocation, or every manufacturer battery policy.

## Existing implementation and delivery boundaries

On October 19, GitHub main for `curfew-android` was `6c7062c14d7b1765912f6699524fdbe07086b55f`. Its alarm engine repeats two-minute ringing intervals separated by one-minute quiet intervals. It has verified-success and override outcomes, rather than finite exhaustion. Its arming path currently targets the local device and accepts the selected callback identifier. The readiness evaluator checks exact alarms, notifications, audible channel, test sound, and acknowledgment of device limits. These observations identify reusable work; they do not prove an installed alarm completes the full journey.

The older local Android checkout and macOS Sync documentation contain finite-release assumptions. Each project must reconcile the contract it touches with the persistent wake decision. Do not silently change ordinary scheduled lockout semantics while correcting wake-gate behavior.

Android implementation belongs in `curfew-android`. Shared wire shapes and offline-release semantics belong in `curfew-protocols`. Coordinator changes belong in `curfew-sync`. The Mac consumer belongs in `curfew`. A wire change follows the existing protocol release discipline before updating its consumers. This is a dependency of Priority 1b, not a reason to rebuild account synchronization before Priority 1.

## Project P1: Deliver a functional persistent Android alarm

Template: General Project. Priority: 1. Dependency: none on Priority 1b.

### Executive Summary

Give the owner an Android alarm they can configure tonight and use tomorrow. Complete one phone's schedule, audible execution, authenticated release, and recovery journey using the existing alarm foundation. Account enrollment and another Curfew device are not prerequisites.

### Overview and motivation

The alarm's value is the behavior that occurs when the person is asleep, not the existence of a settings screen or a state machine. The person must know that the alarm is armed, hear it at the chosen time, understand what releases it, and see an accurate result. A successful build does not establish any of these physical-device behaviors.

### Scope and goals

Support one-night and recurring alarms, clear next-occurrence status, permission readiness and rehearsal, persistent ringing, one authenticated callback release path, and recovery across supported Android lifecycle events. Preserve the user's explicit choices across restart and network loss. The callback must be configured and validated before the product claims that the complete wake routine is ready.

### Non-Goals

Do not require Curfew accounts, multi-device synchronization, a keyholder portal, offline cross-device codes, service calls, a new AI integration, or full device tamper resistance. Test both Android distributions where their behavior differs, but do not expand distribution scope to create a store launch dependency.

### Deliverables, resources, and constraints

Deliver a usable installed alarm, a supported release-verifier setup, a factual armed/ringing/released experience, and an acceptance record. Android engineering needs a controlled verifier and the connected Pixel for P1 acceptance. Non-Pixel testing belongs to later compatibility work and does not gate P1. Dates and new service spending remain unset. Fix the Android CI setup failure before using CI as evidence. Existing unit, instrumentation, installed-build, and physical-device results remain separate.

### Risks and acceptance gate

The largest risks are silent scheduling failure, missing or inaudible presentation, a release condition that cannot succeed, and lost active state after recovery. P1 is accepted only after the real schedule-to-ring-to-authorized-release journey works on the supported devices, including an offline ringing case. The owner must have a documented deliberate recovery path. Invalid or unavailable confirmation never becomes a successful wake result. Roll back a new scheduling or recovery path if it loses an armed occurrence; preserve the saved schedule and evidence of the failure.

### P1.1: Set a one-night or repeating alarm and see what is armed

Template: General Task.

**Overview.** The person chooses when Curfew should wake them. Finish the existing setup so a one-night alarm and a weekly recurrence both result in a durable, understandable next occurrence. Daily use centers on time and recurrence rather than raw campaign configuration.

**Acceptance Criteria.** The person can create, edit, enable, and disable the supported schedules. The next occurrence shows its actual date and local time. A one-night alarm does not accidentally become recurring, and editing the next alarm does not duplicate it. Timezone changes, DST gaps and overlaps, and a time already passed have defined behavior. Restart preserves the armed state. Saving offline does not depend on the coordinator. An incomplete release condition is identified before the app claims the full routine is ready.

**Context.** Reuse the existing wake-time resolver and scheduler. Decide recurrence behavior from the product contract before implementing it. Keep the occurrence identity stable across recovery and distinct across repeated mornings. This task does not enroll other devices or change an active occurrence through an unrelated future-schedule edit.

### P1.2: Hear persistent ringing and understand alarm readiness

Template: General Task.

**Overview.** At the scheduled time the phone must attempt audible wake behavior while locked or with Curfew out of the foreground. Use the existing two-minute ringing and one-minute quiet cadence as the initial default. Repetition ends only through authorized release or recovery, not exhaustion.

**Acceptance Criteria.** Setup checks actual required permissions and channel audibility, and offers a real test sound. A supported fallback is clear when full-screen presentation is unavailable. The ringing screen identifies the current wake condition and provides its action without ordinary dismiss or snooze. Quiet intervals do not mark the occurrence complete. Loss of internet does not stop ringing. Denied permissions, audio-focus changes, DND, and manufacturer restrictions have observed outcomes and honest readiness states. Accessible controls and content remain usable on the lock-screen path.

**Context.** The existing foreground playback service and readiness evaluator are the starting point. Test actual alarm audio rather than treating a notification post as proof. Preserve platform limits and do not add broad new permissions merely to claim stronger enforcement.

### P1.3: Stop the alarm through one authenticated release condition

Template: General Task.

**Overview.** Complete the existing generic HTTPS verifier path so the configured integration or trusted keyholder can release the phone's current wake occurrence. Make the setup understandable without building a new delegation portal. A working alarm requires a working way to satisfy its condition.

**Acceptance Criteria.** A controlled verifier completes the real arming-to-release journey. A valid current approval stops audio and records the actual outcome. Pending, unavailable, malformed, expired, future-dated, replayed, and wrong-occurrence responses leave the alarm active. Retried approval is harmless. The person sees the condition label and can open the supported action. Setup verifies that the integration is configured rather than treating any HTTPS-looking text as a usable release path. Deliberate owner recovery is documented and recorded distinctly from a verified wake.

**Context.** Reuse the existing callback authentication and polling work. Curfew account enrollment is not needed for this phase. A trusted person can operate an external verifier first. Do not fabricate offline approval when that verifier is unreachable. Shared wire changes, if needed, still belong in protocols first.

### P1.4: Recover and accept the complete alarm on real Android devices

Template: General Task.

**Overview.** Prove that the alarm remains usable through the lifecycle failures a real morning encounters. Consolidate scheduling, persistence, presentation, and release evidence into one acceptance record before starting network integration as the main delivery effort.

**Acceptance Criteria.** Process death, app relaunch, package replacement, reboot, wall-clock change, timezone change, and permission revocation have explicit saved-state behavior. Reboot coverage distinguishes before-first-unlock limits from recovery after unlock. Recovery neither duplicates ringing nor silently releases an active occurrence. Tests cover the engine, scheduler, callbacks, and persistence. Installed checks on the connected Pixel include locked-screen delivery, Doze, audible playback, fallback presentation, offline ringing, reconnection, and authorized release. CI/build results and device observations are labeled separately. Every advertised recovery behavior has evidence or an explicit support limitation.

**Context.** Existing recovery planners and tests are baseline coverage, not current acceptance. Use controlled state and a verifier without arming the owner's real schedule during development. Record how to recover from a bad build and preserve the distinction between an emergency release and satisfying the wake condition.

## Project P1b: Connect the accepted alarm to the Curfew device network

Template: General Project. Priority: 1b. Blocked by: Project P1 acceptance.

### Executive Summary

Extend P1's accepted wake occurrence to the owner's enrolled Curfew devices. A valid release on the phone should release the corresponding wake gates online, while an offline device can accept a short paired code. Each device retains local enforcement authority.

### Overview and motivation

The owner uses Curfew to maintain a deliberate relationship with their devices. The default should therefore be one coherent wake routine across their network, rather than a nightly device-selection exercise. The system must nevertheless distinguish intended participation from observed application, especially when a Mac is asleep or offline.

### Scope and goals

Make enrollment and pairing turnkey, default eligible devices into the routine, preserve exclusions, distribute the occurrence and release authority, apply the corresponding local wake gates, and provide offline release through a code revealed only after phone authorization. Show pending, applied, released, excluded, revoked, and unreachable states accurately.

### Non-Goals

Do not rebuild P1's alarm, add service calls, promise remote reachability during a partition, add mandatory challenge-response interaction, control another person's device, or use morning release to override unrelated scheduled restrictions. A first-party keyholder portal is later work; the existing verifier remains a usable release authority.

### Deliverables, resources, and constraints

Deliver an accepted Android-to-Mac routine, stable protocol contracts, truthful per-device state, automatic pairing or QR setup, and offline unlock codes. Protocol, coordinator, Android, and Mac maintainers must coordinate versioned delivery. Use controlled accounts and test devices. No date or new service budget is assumed.

### Risks and acceptance gate

The main risks are stale release proof, mismatched occurrences, disconnected devices that appear released, and a code available before the wake condition succeeds. Accept P1b only when online and partitioned journeys satisfy the same release authority. An ordinary scheduled lockout keeps its saved unlock time; a configured wake gate needs proof. Preserve owner recovery and revocation limits. If compatibility fails, disable the new network routine without breaking P1's local alarm.

### P1b.1: Pair devices and make participation the default

Template: General Task.

**Overview.** The owner should connect their existing Curfew devices without handling keys or constructing a device group each morning. Support encrypted account provisioning or a QR pairing flow and explain the device's role in the wake routine.

**Acceptance Criteria.** Eligible enrolled devices join future wake occurrences by default. The owner can exclude a device, and that exclusion persists across reconnect and schedule changes. New enrollment clearly discloses participation and handles an already active occurrence without surprise immediate lockout. Revocation removes future authority and describes its offline propagation limit. The UI distinguishes a phone's alarm role from a Mac's wake-gate role. Pairing never exposes the shared secret as routine user-facing content.

**Context.** Build on existing Curfew enrollment and encrypted settings. Initial setup may need connectivity; the paired release check must later work locally. All devices belong to the owner. Delegating wake release is a bounded authorization, not general access to account or device settings.

### P1b.2: Apply the same wake occurrence and local gate across devices

Template: General Task.

**Overview.** The network must agree which wake occurrence is active and which devices should participate. Each device stores enough confirmed state to enforce locally while the coordinator is unavailable or the device is asleep.

**Acceptance Criteria.** The phone's occurrence identity and eligible targets reach each participant before their state is reported as applied. Offline devices follow their last confirmed routine and reevaluate on wake or relaunch. A remote future-schedule change does not masquerade as received by an unreachable device. UI states separate intended, pending, applied, excluded, and unreachable participation. Persistent wake gates do not inherit the obsolete finite-exhaustion deadline. Ordinary scheduled lockouts retain their own start and end rules.

**Context.** Reconcile the current finite/infinite contract conflict across protocols, coordinator, and native consumers. Follow versioned protocol publication before consumer updates. Coordination cannot guarantee simultaneous state changes during a partition. Do not infer acknowledgment from an accepted server request.

### P1b.3: Propagate authorized release and converge safely after reconnect

Template: General Task.

**Overview.** A valid wake release on the phone should reach all participating devices without the owner repeating the condition. Each recipient must independently verify that the proof applies to its current wake gate.

**Acceptance Criteria.** Only a valid current release or bounded authorized override releases the relevant gate. Duplicate delivery is harmless. Expired, replayed, wrong-device, wrong-occurrence, and revoked authority cannot release it. Polling and delivery recovery converge after interruption; push or sockets do not become the sole correctness path. A sleeping or disconnected Mac receives current state when it returns. The UI reports confirmed release per device and never claims all devices released while acknowledgments are missing. Unrelated evening lockouts remain enforced.

**Context.** Reuse P1's release outcome rather than asking the coordinator to infer wakefulness. The coordinator carries authorized state; devices retain enforcement authority. A newly disconnected device may retain a gate until it obtains proof or the owner uses the documented recovery path.

### P1b.4: Unlock an offline device with a paired phone code

Template: General Task.

**Overview.** After the phone has valid release authority, the owner can reveal a short code and enter it on an offline Mac. Pairing provisions the required secret automatically. The interface says “Unlock another device” and does not expose TOTP terminology or add challenge-response steps.

**Acceptance Criteria.** The code is unavailable until the current wake condition has succeeded or an authorized recovery grant applies. A paired Mac can verify it without internet and release only its eligible active wake gate. Clock tolerance, failed-attempt limits, successful-code reuse, next-day reuse, key rotation, and revocation limits have defined behavior and tests. An unavailable external verifier does not make a code appear. A typed code does not claim other disconnected devices have received it. Reconnection reconciles the offline release without re-locking the accepted occurrence or releasing another one.

**Context.** Standard TOTP alone is not occurrence-specific. Define the local eligibility window and consumption rules in the shared contract so a still-valid time code cannot release a different occurrence. Use the simplest paired-code design that meets those requirements; keep its mechanics hidden. Do not reuse account-login TOTP secrets. Add QR or other transfer convenience only if the basic typed-code journey needs it.

## Architecture: application/container diagrams

These diagrams show applications and the messages between them. They do not mix classes or helper functions into the application boundary.

P1 keeps the alarm and its enforcement state on Android. The external verifier supplies approval, and a failed connection supplies no approval.

```mermaid
flowchart LR
  A[Curfew Android app<br/>Schedule, ring, verify, recover]
  V[Configured wake verifier<br/>Trusted keyholder or integration]
  A -->|Authenticated current-occurrence check| V
  V -->|Valid approval or pending| A
```

P1b adds coordination between the Android and Mac applications. The direct offline-code path carries existing release authority when internet synchronization cannot deliver it.

```mermaid
flowchart LR
  A[Curfew Android app<br/>Wake alarm and release authority]
  V[Configured wake verifier]
  S[Curfew Sync service<br/>Enrollment and authorized state delivery]
  M[Curfew macOS app<br/>Local policy and wake gate]
  A -->|Current-occurrence check| V
  V -->|Authenticated approval| A
  A <-->|Confirmed routine and release state| S
  S <-->|Confirmed routine and release state| M
  A -.->|Owner enters paired offline code after release| M
```

## Verification and handoff

This change defines product scope only. It adds no production behavior or tests and makes no build, device-readiness, or release claim. P1 acceptance must precede P1b acceptance. Keep the Docket project boundary at these two outcome groups; each numbered feature becomes a General Task with the overview, acceptance criteria, and context above. Do not expand these into another general Android-app launch plan.

The interactive companion distinguishes missing proof from proof already held on the phone. Its controls explore scenarios; they are not proposed product controls or an approval bypass. The simulator assumes a reachable coordinator when both devices have internet, valid pairing, and clocks within the accepted code tolerance. It does not replace the explicit recovery and revocation tests.
