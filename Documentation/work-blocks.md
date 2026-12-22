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

## Websites during a block

Website limits never depend on Docket. Setup needs only the Curfew Browser
extension to answer once. The first answer turns the "Chrome websites" switch
on, and turning it off later sticks. Before that the row offers "Add to
Chrome…", which opens the Chrome Web Store listing in builds that carry the
extension's ID. None of this needs a Docket account. While a block runs with no Docket task, the native host
publishes a `browser-policy/1` snapshot built from the block alone: the
profile's sites as scopes, no grants, the block's break as `breakEndsAt`, and a
`workBlock` object with the block's title and planned end. The work block tick
in `CurfewAppModel` republishes it once a second only when the merged block
policy changes, so Chrome follows a block that starts, breaks or ends without
waiting for a Docket poll. A stored block policy is cleared as soon as the
block ends; the rule that keeps a retained Docket policy until Docket confirms
its end does not apply to it.

Chrome's blocked page for a block works like the Mac's blocked-app panel. A
typed reason opens the site until the block ends: the app adds its origin to
`addedWebScopes` on every running block, so it leaves with the block, and blocks
saved before this field load with none. **Take a 15-minute break** spends the
block's one break through the native host's `take_break` request, and the
page's Settings link opens Settings → Work blocks through `open_settings`. The page also
counts the block down, and its snapshot carries `startedAt` and `canTakeBreak`
for that. Only requests whose session ID is the work blocks' own session are
answered here; a running Docket task keeps its own review, with the block's
sites added. `Documentation/chrome-extension.md` describes the page.

Rollback: reverting this change returns Chrome to Docket-only limits. Blocks
started by hand, by calendar or by script then limit apps but not Chrome.

## Apps during a block

`WorkBlockAppEnforcer` keeps every app outside the running block in the
background. It reacts when an app activates or launches, and it checks the
front app every two seconds for apps that come forward without either
notification. It starts with enforcement in `CurfewAppModel.start()` and never
runs in a demo or the unit-test host.

When the front app is not allowed, the enforcer hides it, brings back the last
allowed app and shows the blocked-app panel. An app that fails to hide twice
within ten seconds is quit, unless it is one Curfew never quits. The panel
names the app and the block and offers two ways through:

- "Allow until block ends" needs a typed reason of at least ten characters.
  The app then stays allowed in every running block until that block ends. A
  later report from the block's source never removes it. The reason gates the
  action and is not stored.
- "Take a 15-minute break" pauses app blocking. Each block allows one break.

An app the block's list does not cover is not hidden at once. The enforcer
sends it to `WorkBlockJudge` as an `app_activate` change with the app's name
and its focused window's title, read through Accessibility. The app stays in
front for the at most two seconds the judge takes, and the enforcer then
acts on the verdict. A new window title in an app the judge allowed is
judged again as a `window` change, so a work app cannot become a way into
something else. The blocked panel receives the verdict with its reason.
Other browsers never reach the judge.

Some apps are never hidden: Curfew, Finder, System Settings, the protected-work
terminals, the apps macOS needs to stay usable, and the password manager chosen
under Settings → Work blocks → Always open.

The audit log records `work_block.app_decided` with only the bundle ID and the
decision. It writes one event each time the front app changes during a block,
and one for every block.

## Judging each change

During a block, every change to what is in front of the owner goes to
`WorkBlockJudge` in CurfewKit. A change is an app launch, an app coming to the
front, a new window title, a Chrome tab navigation or activation, or a switch
of Chrome profile. Each change becomes an `EnvironmentChange`, and the judge
answers with a `WorkBlockVerdict` that says allow or block, gives a short
reason, names how far a cached answer reaches (`exact`, `host` or `app`) and
records what decided it.

The judge answers in this order and stops at the first answer:

1. The safety set (`safetySet`). Curfew, Finder, System Settings, the
   protected-work terminals and the password manager are always allowed.
   Chrome itself is allowed because each tab is judged on its own, and every
   other browser is blocked. An empty tab is allowed, and a tab that is not a
   website is blocked.
2. The block's required apps and sites (`required`). These are the running
   profiles' allow lists plus the apps and sites the trigger put in the
   block's context.
3. The owner's "Allow until block ends" (`owner`).
4. An earlier model verdict in the same block (`cache`). The cache is keyed
   by the running blocks' IDs, so a new block starts empty. A tab verdict
   covers at most its host and never all of Chrome. Fail-closed verdicts are
   never cached.
5. The on-device model (`model`). It receives every running block's context:
   the title, the details (the calendar event's notes or the Docket task's
   description), the required apps and the required sites.

If the model throws or takes longer than two seconds, the judge blocks
(`fail_closed`) and the blocked panel says that Curfew could not check the
change. A block never opens because the model failed.

If the Mac has no model at all, the block works from its list alone, as it
did before the judge existed. The safety set, the required apps and sites and
the owner's allowances still pass, everything else is blocked with the reason
"This isn't on the block's list", and `WorkBlockJudge.checksWithModel` is
false so the panel and Settings can say that this Mac checks against the list
only.

On the Mac the model is Apple Foundation Models
(`FoundationModelsWorkBlockJudge`), which needs macOS 26 and Apple
Intelligence. A small open model through llama.cpp for Macs without Apple
Intelligence is planned and uses the same `WorkBlockModelJudge` protocol.

In Chrome, a work block leaves out the catch-all blocking rule so an
unlisted site loads normally without a pre-load screen. When the top-level
navigation commits, the extension sends `judge_destination` to the native
host with the site, the tab's title and the Chrome profile. When the judge
allows the site, Curfew adds it to the block's websites at the reach the
verdict named (the exact page for `exact`, the whole origin otherwise),
publishes the new policy and the tab stays open unchanged. When the judge
blocks it, the extension saves the denied site and reason for the current
block, installs a blocking rule below the allow rules so later visits stop
before rendering, and redirects the tab to the blocked page with the judge's
reason. If the native host fails or times out, the tab still goes to the
blocked page without caching a blocking rule. Docket task sessions keep
their catch-all blocking rule and never send `judge_destination`.

The verdict and change names match `schemas/work-block-provider.json` in
curfew-protocols 0.0.18 (`safety_set`, `fail_closed`, `chrome_profile` and so
on), so a verdict can cross to a provider plugin or another device unchanged.

The calendar trigger sends the event's title, its notes as details, and
every web link in the notes or the event's URL field as a required site. A
link opens its whole site, because a meeting or document link rarely covers
everything the work needs there. Docket sends the task's title and its
description, which reaches Curfew in the browser policy snapshot's
`task.description` field. Profiles still add their allow lists on top.

Each observation carries a `WorkBlockContext`. A trigger that sends no
context gets one with the title alone. Blocks saved before contexts existed
load with that same fallback.

## Providers and plugins

A provider is anything that starts, extends, describes or ends work blocks.
The calendar is one (`WorkBlockCalendarTrigger` conforms to
`WorkBlockProvider`), and the owner can add their own. Every provider speaks
`WorkBlockProviderEvent`, the shape `schemas/work-block-provider.json` in
curfew-protocols 0.0.18 defines: `started`, `extended`, `context_updated`,
`ended` and `health`. The engine applies them under its usual rules, so an
event can extend a block or change what it is about, and `ended` ends only a
block that never promised an end. Owner-defined providers share the `hook`
source, and their keys are stored as `<provider id>/<key>` so two plugins
never collide. A `health` event that reports a provider unhealthy keeps its
blocks running and marks the policy unhealthy, as for every source.

Docket still reports through the Chrome native host. It moves behind the same
interface once PR 242, which owns the native host, lands.

### Script and agent plugins

Each plugin is a folder `Plugins/<id>/` under Curfew's Application Support
folder, holding a `plugin.json`:

```json
{
  "schemaVersion": "work-block-plugin/1",
  "id": "plan-my-day",
  "name": "Plan my day",
  "kind": "agent",
  "command": "claude",
  "arguments": ["-p", "Read my calendar and print a work-block-provider/1 event per block"]
}
```

`WorkBlockPluginHost` reads every folder at launch, skips any whose
`plugin.json` is invalid or whose folder name is not the plugin's `id`, and
runs each `script` or `agent` command from its folder. A command without a
leading `/` is found on `PATH` through `/usr/bin/env`. Each line the command
writes to standard output is one event. A line that is not a valid event, or
that names another provider, is dropped, so a plugin cannot speak for Docket
or another plugin. When the command exits, Curfew restarts it after five
seconds, doubling the wait up to five minutes while it keeps exiting within a
minute. An agent plugin is the same thing with a command that runs an AI CLI.

### Local callback

Apps on the Mac can send the same events to the loopback endpoint with
`POST /v2/provider-events` and the bearer token, next to the existing
`POST /v1/work-blocks`. The endpoint answers 200 when the engine applied the
event, 422 when the engine kept the block as it was, and 400 for an event that
does not match the schema.

### Remote webhooks

A provider outside the Mac posts a `WorkBlockWebhookDelivery` to the owner's
Curfew Sync relay (`POST /webhooks/work-blocks/:endpointId`). The relay checks
the HMAC-SHA256 signature over `deliveryId`, `sentAt` and the canonical JSON of
the event with the secret Curfew issued for that provider
(`POST /sync/work-block-webhooks/providers`), refuses deliveries older than five
minutes or seen before, and serves verified events to enrolled devices at
`GET /sync/work-block-webhooks/events`. The Mac polls that endpoint during
account sync ticks, tracks its cursor locally, and applies each event through
the same path as a local callback.

## Starting a block by hand

Each profile in Settings has a Start button for 25, 50 or 90 minutes. A block
started there has a planned end, so nothing in the app ends it early.

## Browsers during a block

Sites during a block go through Chrome, where the Curfew extension enforces
the block's sites. Every other browser Curfew recognizes is blocked as an app,
even if a profile lists it, and its notice offers no reason field. The list is
`WorkBlockBrowsers.otherBrowserBundleIDs`.

Chrome stays usable only in a profile that runs the extension. Each profile's
extension reports focus changes with a random profile key, and
`ChromeProfileCheck` decides what is in front:

1. If a profile seen in the last 90 seconds claims focus, the window belongs
   to a profile with the extension, and Chrome stays.
2. If Chrome has been in front for 1.5 seconds since the last report and no
   profile claims focus, the window belongs to a profile without the
   extension. Curfew minimizes that window through Accessibility, or hides
   Chrome if it cannot, and shows a notice asking for the extension in that
   profile.
3. Before those 1.5 seconds pass, Curfew waits and checks again.

Curfew skips this check in a build without a Chrome Web Store ID, unless the
extension has connected on that Mac before. Nobody can add the extension to
such a build, and every other browser is closed, so the check would leave no
browser at all. Chrome is then open to every website during a block, and
Settings hides its Chrome rows.

A profile key never names the profile. A blur from one profile never revokes
another profile's claim, because each extension only sees its own windows.

## Calendar

The owner picks one calendar under Settings → Work blocks → Calendar. Every
timed event on it is a work block from its start to its end, and all-day
events are ignored. The block uses the profile whose name matches the event
title, or the default profile. `WorkBlockCalendarTrigger` reads the calendar
when it changes (`EKEventStoreChanged`) and every 60 seconds.

Curfew asks for calendar access only when the owner picks a calendar, and the
trigger does not require Plus. If access is denied, Settings shows a row that
opens the Calendars privacy pane instead of failing.

An event that grows extends its block. An event that is shortened, moved or
deleted mid-block sends nothing new, so the engine keeps the block's original
end.

## Keeping a block running

A block is a commitment, so the ways to get out of one early are closed while it runs.

- Quitting or killing Curfew does not end the block. The block is saved on disk and survives a restart. While a block runs, Curfew touches `WorkBlocks/app-heartbeat` every second. The privileged helper checks that file every 15 seconds. When it is more than 30 seconds old, the helper launches Curfew again in the signed-in user's session. The supervisor login item relaunches Curfew without its usual back-off delay, as it does during a lockout. Outside a block, the helper leaves a quit Curfew alone.
- "Chrome websites" in Settings → Work blocks stays on until the block ends and shows a lock with the time it unlocks. Turning it on during a block is still allowed.
- Moving or deleting the calendar event, finishing the Docket task early, or a script's request cannot end the block. A source can end only a block that never promised an end.

`sudo curfew-ctl break-glass` is the one way to end a block early. It ends every block that started before the release, whatever started it. The Docket task or calendar event that started a block cannot start it again. A task or event that starts after the release starts a new block as usual.

## Settings

Settings → Work blocks holds everything about blocks, in four groups. "Now" shows the running block, when it ends and its one 15-minute break. "Starts from" has one row each for Docket, Calendar, and scripts and assistants. Each row opens a page with its connection, its choice of calendar or its commands. "Profiles" lists the saved profiles, each with its apps and websites. "While a block runs" says what a block limits: apps, Chrome websites, other browsers, and the password manager that stays open. The Chrome websites switch is locked during a block. Integrations keeps only the command-line tool and AI assistants.

## Shipping work blocks to end users

Work blocks are ready for people outside the team only when all of these hold.
Track each one against the signed release that ships it.

1. **Signed candidate.** A push to `main` with the enforcement changes builds a
   signed, notarized candidate on the Sparkle beta feed (`Documentation/RELEASE.md`).
   A local Xcode build is a fallback for maintainers, never the install path in
   user help.
2. **Chrome Web Store listing.** Website limits need the Curfew Browser
   extension from the Web Store. People can't be asked to load an unpacked
   extension. Upload the draft, pin its key and item ID, and submit the
   production package as `Documentation/chrome-extension.md` describes, using
   the copy in `web/extension/store-listing.md`. Store review takes days, so
   submit before the app release. Until the item is listed, `web/docs/work-blocks.mdx`
   keeps its note that website limits are not available.
3. **Setup inside the app.** A person must reach a working block from the app
   alone: Accessibility, the helper, a first profile, the password manager,
   the extension and, optionally, a calendar or Docket. Help pages explain;
   they don't replace setup.
4. **Signed-build walkthrough.** On the candidate, confirm on a clean Mac that
   a manual block hides a non-allowed app, a calendar event starts a block,
   quitting Curfew mid-block relaunches it within 30 seconds, and
   `sudo curfew-ctl break-glass` ends the block. Record the result in
   `Documentation/release-evidence`.
5. **Promotion.** The owner promotes the reviewed candidate with
   `./run release promote`, which publishes the GitHub Release, the Homebrew
   cask and the production Sparkle feed.

Rollback: withdraw the release with `studio.yml` `action=withdraw`. Work blocks
store state only under Application Support `WorkBlocks`, so an older build
ignores it. Removing the extension from the Web Store disables website limits
without affecting app limits.
