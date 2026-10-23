# Curfew Android MVP: bedtime lockout and Sunrise

Reader: Curfew's product, Android, protocol, and device-enforcement maintainers.
Action: Deliver both local bedtime lockout and local Sunrise before accepting the Android MVP.
Date: October 19, 2026.
Status: Product scope only. Codex saved the bedtime project and four backlog tasks through the Docket connector. No implementation acceptance is claimed.

The owner clarified that the Android MVP has two required capabilities. **Curfew** means bedtime lockout. **Sunrise** means waking up. The earlier alarm plan covers Sunrise P1 and its network extension P1b; it does not cover the entire MVP. The owner’s earlier Sunrise delivery order remains in effect.

The [Android initiative](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/initiatives/01M5AXW5ZZAE144JGFH5TJ0FYF) contains the [bedtime project](https://clearthedocket.com/orgs/01KY2ZK3JXKTE6RENXVVJN2Y19/projects/01M5AY6Q8GWGQBW79TGE6JRR5K) alongside the two Sunrise projects. Both local capabilities require installed-device acceptance. The [Sunrise plan](./alarm-delivery-plan.md) retains its alarm and network scope.

# Executive Summary

Deliver Curfew's bedtime lockout on Android as a required part of the MVP alongside Sunrise. The owner chooses a bedtime boundary, and the phone restricts the supported distracting use during that interval. A warning alone does not satisfy this project.

# Overview

Curfew names the bedtime restriction. Sunrise names the wake alarm and its release condition. A person must be able to use each local capability without connecting another device. The combined product supports stopping at night and getting up in the morning.

For example, the owner chooses a 23:00 bedtime and a 07:00 scheduled end. Curfew applies the saved bedtime policy even without internet. If a separate Sunrise wake gate remains active at 07:00, reaching the bedtime end does not falsely satisfy Sunrise. The interface must show which restriction still applies and why.

## Motivation

The earlier Android plan covered the morning half and left out the actual curfew. That would ship an alarm companion rather than the MVP the owner requested. Bedtime lockout is a separate outcome group because its enforcement, release rules, and acceptance evidence differ from an audible alarm.

# Scope

Deliver an understandable, locally enforced Android bedtime restriction with saved scheduling, essential access, explicit recovery, and correct coexistence with Sunrise.

## Goals

- The owner can configure a bedtime interval and see the actual next boundary.
- The installed app prevents the declared restricted use on supported personal Android devices.
- Setup verifies the permissions and capabilities required by the chosen enforcement approach.
- Saved policy continues offline and recovers correctly after supported lifecycle events.
- Essential access and deliberate recovery remain available.
- Bedtime and Sunrise restrictions retain their own authority and release rules.

## Non-Goals

- A reminder, dimmed screen, or dismissible notification does not count as lockout.
- This project does not add an enterprise device-management enrollment requirement by default.
- Accountability calls, a keyholder portal, and store promotion remain outside the MVP delivery work.
- This project does not change the established P1 Sunrise alarm and P1b network delivery order.

# Deliverables

Deliver four feature tasks: schedule and enforcement contract; actual local restriction with essential access; offline persistence and recovery; and combined bedtime-to-Sunrise acceptance.

The first task must establish the exact Android enforcement scope with current official platform and distribution requirements and installed-device evidence. Do not claim system-wide lockout before proving it. Document whether the accepted mechanism restricts selected apps, all declared non-essential apps, or another explicitly supported surface. A narrower technical prototype does not silently redefine the product requirement.

# Resources and Budget

Android engineering needs controlled test schedules and the connected Pixel. Additional manufacturers belong to later compatibility work and do not gate the initial MVP. Use current official documentation and test the supported distribution variants where capability differs. Dates, assignees, spending, and daily allocation remain unset.

# Constraints and Risks

The Android enforcement mechanism and distribution constraints still require verification. This is an implementation prerequisite, not evidence of impossibility. Prove actual prevention of restricted use and distinguish it from visual presentation. Record observed bypasses and unsupported states.

Permission revocation, reboot, process loss, clock changes, and unavailable local state require explicit outcomes. The app must not display an enforced state when it cannot enforce. Preserve emergency access and owner recovery. A Sunrise release only removes the matching morning gate; it cannot release an active bedtime interval. Revert a faulty enforcement path through the documented recovery procedure while preserving the saved policy.

Prepared by Codex from the owner's MVP clarification on October 19, 2026. This is planned work and does not claim implementation acceptance.

# Feature tasks

## Configure bedtime and prove the supported Android lockout contract

### Overview

Make bedtime a real scheduled restriction on the Android phone. The owner needs a chosen start and end, the intended restricted-use scope, and an accurate armed state. Establish the enforcement mechanism before presenting a lockout as ready.

### Acceptance Criteria

The owner can set and change a one-night or recurring bedtime interval. The interface shows the next actual start and end, including an overnight interval such as 23:00–07:00. DST, timezone changes, passed times, overlapping intervals, and edits during an active interval have defined outcomes.

A documented capability decision identifies the installed Android mechanism, required access, supported devices and distributions, intended blocked surface, observed bypasses, and applicable distribution requirements. Current official documentation and a physical-device proof support the decision. If selected-app restriction is the available approach, make that scope explicit rather than claiming complete device lockout. A dismissible reminder does not pass. Setup verifies readiness and reports revoked or missing access accurately.

### Context

Curfew means bedtime lockout; Sunrise means waking up. Both are required for the Android MVP. Work in curfew-android and audit existing schedule and enforcement code before adding another engine. Keep a local bedtime usable without account enrollment or a coordinator. Do not assume that the macOS enforcement mechanism transfers to Android. Preserve the owner's P1 alarm and P1b network sequence.

Prepared by Codex from the owner's MVP clarification. This task records planned work.

## Enforce bedtime restrictions while preserving essential access

### Overview

Apply the saved bedtime policy at its boundary and prevent the declared distracting use. The experience must explain the active restriction and available essential actions while avoiding an ordinary dismiss path that defeats the commitment.

### Acceptance Criteria

On a supported installed build, entering a restricted surface during bedtime produces actual prevention under the accepted contract. Tests exercise leaving and reopening apps, returning through recent apps or supported navigation routes, and changes in foreground use. A warning or overlay that leaves the restricted action available does not count as enforcement.

The lockout shows its reason and scheduled end. Define and verify essential access, including emergency calling, the Sunrise alarm and release action, and deliberate owner recovery. Required exception paths remain usable with accessibility services and supported screen-reader interaction. An exception applies only to its declared purpose and does not disable the whole bedtime policy. Missing enforcement access produces an honest degraded state.

### Context

Use the mechanism and supported scope established by the bedtime contract task. Keep recovery distinct from completion of the scheduled interval. Do not require broad new account or delegation capabilities to make local bedtime work. Record the installed device, permissions, restricted surface, and observed result separately from unit-test results.

Prepared by Codex from the owner's MVP clarification. This task records planned work.

## Preserve bedtime enforcement offline and through Android recovery

### Overview

A saved bedtime must not depend on internet access at the moment it begins or ends. Restore the correct local restriction after supported lifecycle events without silently extending, dropping, or duplicating it.

### Acceptance Criteria

With internet unavailable, the phone evaluates its last confirmed bedtime schedule and enforces the declared restriction. The scheduled end follows that bedtime rule even if the coordinator cannot be reached. A remote edit is not shown as received until the phone receives it.

Process death, relaunch, reboot, package replacement, wall-clock change, timezone change, and access revocation have defined outcomes and behavior tests. Reboot testing distinguishes before-first-unlock and after-unlock behavior. Recovery reconstructs the current interval from saved state and does not treat a lost connection as permission to unlock. The interface reports failed readiness rather than claiming enforcement. Deliberate recovery works under the documented supported offline conditions and records the actual reason.

### Context

Reuse the local schedule and persistence model where it satisfies bedtime semantics. Sunrise has a different release condition and must not inherit a timed bedtime release. Keep failing-first automated evidence, installed recovery checks, and manufacturer-specific limits separate. Preserve the saved policy and provide a tested rollback route for a bad enforcement build.

Prepared by Codex from the owner's MVP clarification. This task records planned work.

## Accept the complete Curfew bedtime and Sunrise morning routine

### Overview

Verify the Android MVP as a full night-to-morning routine. Bedtime restriction and Sunrise alarm must work independently and together. Neither capability substitutes for the other.

### Acceptance Criteria

On the connected Pixel, the owner can configure bedtime, reach the restriction boundary, observe blocked declared use, reach the scheduled end, hear Sunrise at the chosen time, and complete its authorized release condition. The bedtime restriction does not block Sunrise playback, its verification action, or deliberate recovery.

When bedtime and Sunrise overlap, the phone evaluates both policies. Ending bedtime does not mark Sunrise successful. Releasing Sunrise does not remove a still-active bedtime restriction. The interface identifies each remaining restriction and its release rule. Offline bedtime enforcement and offline alarm ringing both have installed evidence. An unreachable external verifier supplies no new approval.

The acceptance record distinguishes unit tests, CI, installed builds, real audio, and actual prevention of restricted use. Local Curfew and local Sunrise are both required to accept the MVP. Network acceptance remains covered by P1b; optional calls do not block this gate.

### Context

This task depends on the accepted P1 Sunrise alarm and the bedtime enforcement/recovery outcomes. Use controlled fixtures and devices instead of arming the owner's real restrictions. Record unsupported states and recovery steps. Keep protocol changes in curfew-protocols before consuming them in Android, Sync, or the Mac.

Prepared by Codex from the owner's MVP clarification. This task records planned work.

# Policy state diagram

This state machine shows the four combinations of bedtime restriction and a pending Sunrise gate. Releasing one policy removes only its own restriction.

```mermaid
stateDiagram-v2
    [*] --> Neither
    Neither --> Bedtime : Bedtime starts
    Neither --> Sunrise : Sunrise gate starts
    Bedtime --> Both : Sunrise gate starts
    Sunrise --> Both : Bedtime starts
    Both --> Sunrise : Bedtime ends
    Both --> Bedtime : Sunrise authorized release
    Bedtime --> Neither : Bedtime ends
    Sunrise --> Neither : Sunrise authorized release
```

# Verification boundary

This document adds product scope. Implementation must establish the Android enforcement mechanism with current platform evidence, failing-first behavior tests, and installed-device checks. No production code changed in this planning work. Dates and assignments remain unset.

