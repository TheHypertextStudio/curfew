# Work blocks

This document tells Curfew maintainers how work blocks start, grow and end,
and which rules every enforcer must keep. A work block is a commitment
device: once it starts, the owner can only widen it on purpose, and no
trigger can quietly shorten it.

## One engine for every trigger

`WorkBlockEngine` in CurfewKit is the only place that decides whether a block
is running. Every trigger reports an observation to it through
`WorkBlockCoordinator`, and every enforcer reads the one merged
`WorkBlockPolicy` the engine returns. No enforcer keeps its own idea of the
current block.

The triggers are Docket (an active task), the calendar, a schedule, a manual
start from Settings, and local hooks. Each observation names its source, a
key that is stable within that source, a title, a start, an optional planned
end and an allow list.

The engine keeps these rules:

1. A block only grows. A later observation for the same block may extend its
   planned end but never move it earlier.
2. An observation older than the last one from the same source is rejected,
   so a delayed report cannot undo a newer one.
3. A block with a planned end runs until that end. Only a block without one,
   such as a Docket task, can be ended by its source.
4. A source that stops answering is marked unhealthy. The block it started
   stays enforced until the source answers again, so an outage fails closed.
5. While several blocks overlap, their allow lists are merged.

The engine state lives in `engine.json` and the profiles in `profiles.json`
under the app's Application Support `WorkBlocks` folder, with owner-only
permissions. A file that does not decode yields an empty engine rather than a
crash.

## Profiles

A profile is a named allow list of apps and sites. A block uses the profile
whose name matches its title: an exact match wins, then the longest profile
name the title contains, then the default profile. Only one profile can be the
default. Settings → Work blocks shows the running block, lists the profiles
and edits them.

## Docket

Docket reports one session at a time. A snapshot starts or continues that
session's block with no planned end, and a nil snapshot ends it. The Chrome
native host publishes Docket's own scopes plus the sites in the running
block's profile, so a profile widens the browser policy and never narrows it.
