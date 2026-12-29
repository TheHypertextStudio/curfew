# Curfew 0.0.x candidate and activation runbook

Public activation is blocked until actual signed-device, provider, retained-data
and operational evidence exists for the exact candidate. Current evidence lives in
`Documentation/release-evidence/v0.0.1.md`; the old v0.1 ledger is historical, not
approval to use a non-0.0.x version. A local build is not distribution proof.

- Apple Events-backed shutdown
- WidgetKit signing + App Group reads
- `SMAppService` privileged helper install/status
- task-scoped Chrome extension and native-host acceptance
- CloudKit / push entitlements and real container access
- notarization / Gatekeeper / DMG smoke testing

- Deployment floor: macOS 26.
- Enabled: WidgetKit, local MCP, authenticated privileged helper, Apple
  Events shutdown, App Group sharing, and Sparkle updates.
- Compiled but hidden and dormant: CloudKit and Calendar.
- Release app entitlements: Apple Events, App Group, non-sandboxed app, and
  disabled library validation for bundled Sparkle XPC services.
- Intentionally absent: iCloud container and APS entitlements.
- App identity: Hypertext Studio, LLC team `T95VDD3A4W`, bundle ID
  `studio.hypertext.apps.curfew`.
- Privacy manifests: `Curfew/Resources/PrivacyInfo.xcprivacy` and
  `CurfewWidget/Resources/PrivacyInfo.xcprivacy` declare zero tracking, zero
  collected data types, and the Required Reason APIs used by each target.

The app manifest declares `UserDefaults` (`CA92.1` and `1C8F.1`), file
timestamps (`C617.1`), and system boot time (`35F9.1`). The widget manifest
declares `UserDefaults` (`CA92.1` and `1C8F.1`) and file timestamps (`C617.1`).
Update the matching manifest and `CurfewTests/App/PrivacyManifestTests.swift`
whenever a target adopts a new Required Reason API category or reason.

The bundle namespace and preserved storage identities are documented in
[Curfew app identity](app-identity.md). Older release evidence describes the
pre-migration identifiers and does not establish acceptance of the new build.

## Release pipeline

Curfew builds, checks and releases through the shared Studio pipeline in
[TheHypertextStudio/release-engineering](https://github.com/TheHypertextStudio/release-engineering).
Read its `docs/standard.md` before you change how anything builds or ships. This
repository holds only the facts in `studio.yaml`, the canonical `run` launcher
and the canonical `.github/workflows/studio.yml`. The conformance gate rejects
any other workflow, toolchain pin, lint configuration, Git hook, copied standard
code, or signing, packaging or deployment script. A fix to the pipeline goes
into release-engineering and never into this repository.

`studio.yaml` declares six components:

| Component   | Kind                            | What the shared pipeline runs                                                                                                                      |
| ----------- | ------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| `app`       | `macos`, `distribution: direct` | SwiftFormat and SwiftLint with the shared configuration, the `CurfewTests` test plan, a Release build, then the `CurfewUITests` plan as acceptance |
| `kit`       | `swiftpm`                       | `swift test` and a release build of `CurfewKit`                                                                                                    |
| `license`   | `cloudflare-worker`, `workers`  | ESLint, Prettier and `turbo run typecheck test build` in `web/worker`, a staging deploy on `main`, and the production health probe                 |
| `extension` | `pnpm`                          | ESLint, Prettier and `turbo run typecheck test build` in `web/extension`                                                                           |
| `website`   | `static-site`, `workers`        | The same checks in `landing`, a link check and Playwright acceptance, a staging deploy on `main`, and the production health probe                  |
| `tooling`   | `scripts`                       | ESLint, Prettier, `node --test` on every `scripts/*.test.mjs`, and `bash` on every `scripts/*.test.sh`                                             |

Run the same steps locally from the repository root:

```bash
./run setup                    # install the pinned toolchain, dependencies and Git hooks
./run check                    # conformance gate, then every component's checks
./run check --component app    # one component only
./run build                    # every component's build
./run acceptance               # UI tests, link checks and Playwright
./run format                   # format the working files with the shared rules
./run format --check           # fail on unformatted files, as CI does
./run commits                  # check new commits against the commit policy
./run doctor                   # report missing tools and release credentials
```

The `app` acceptance step runs the `CurfewUITests` plan, which takes over the
screen. Run it on a Mac you can give up the screen on, never on a shared console.

`./run setup` installs Git hooks that format staged files and check each commit
against `commit_scopes` in `studio.yaml`. The scopes are `app`, `ci`, `docs`,
`dx`, `enforcement`, `license`, `mcp`, `sync`, `ui` and `widget`.

### Release notes

Each release has one notes file, `release-notes/<version>.md`. The candidate job
copies it into the candidate, and promotion refuses a version without it. The
GitHub Release shows the file as written, and the website renders the same file
at `/releases/<version>` and lists every version at `/releases`. The download
button opens `/download-mac`. The website Worker reads the `appcast.xml`
deployed with it and redirects to that version's installer, so the button needs
no edit for a release and never offers one that is not public yet.

If you publish the website by itself, include the live `appcast.xml`. Without
it, installed apps can't check for updates and the button opens the newest
GitHub Release page. Also use a commit whose newest notes are for a public
release, because `/releases` lists every notes file.

Write the notes in plain language with lines such as "Fixed ..." and
"... now ...", and add the file in the change that bumps the version.

### Candidate, beta and promotion

Every push to `main` runs the checks and then the candidate job. For `app` the
candidate job archives a universal Release build with the declared team,
Developer ID identity and the `Curfew Developer ID` and `Curfew Widget Developer
ID` provisioning profiles. It signs every nested binary, notarizes and staples
the app and DMG, and generates a Sparkle appcast signed with
`SPARKLE_PRIVATE_KEY`. The candidate goes to the Sparkle beta feed at once. The
signed installer job then installs the candidate DMG on a fresh hosted Mac,
checks its signature, notarization, bundle identifier and Sparkle keys, and
launches it. The `license` and `website` Workers deploy to staging in the same
run. The candidate manifest records the source commit and the
release-engineering commit that built it.

The owner promotes a reviewed candidate with
`./run release promote --candidate <run id>-<attempt> --evidence <file>`. That
dispatches `studio.yml` with `action=promote`, and the promote job publishes the
exact reviewed bytes without rebuilding them, in this order:

1. It creates the GitHub Release `v<version>` with `Curfew-v<version>.dmg`, the
   Sparkle ZIP and the notes from `release-notes/<version>.md`.
2. It updates `Casks/curfew.rb` in `TheHypertextStudio/homebrew-tap` to the new
   version and DMG digest. The tap owns the cask, so this repository has no
   `Casks/` directory.
3. It deploys the website Worker to production with the candidate's
   `appcast.xml` at `https://thecurfew.app/appcast.xml`, so installed apps see
   the update only after the release download exists.

`./run release inspect` prints a candidate's manifest and digest for review.
`studio.yml` also accepts `action=withdraw`, `reconcile-one`, `health` and
`diagnose`.

### Required credentials

The candidate and promote jobs read these repository secrets:
`APPLE_CERTIFICATE`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILES`,
`APPLE_API_PRIVATE_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`,
`SPARKLE_PRIVATE_KEY`, `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` and
`HOMEBREW_TAP_TOKEN`. `APPLE_PROVISIONING_PROFILES` must hold Developer ID
profiles named exactly `Curfew Developer ID` for `studio.hypertext.apps.curfew`
and `Curfew Widget Developer ID` for `studio.hypertext.apps.curfew.widget`.
Dispatch `studio.yml` with `action=diagnose` to record which secrets the
pipeline can see. The protected local backup of the Apple inputs lives at
`~/.config/curfew/release-credentials`.

### What the shared pipeline does not do yet

The shared pipeline does not yet cover these checks that Curfew needs. Each one
belongs in release-engineering as a standard option, and none of them may come
back as a workflow or script in this repository.

1. Upgrade an older signed build to the candidate through Sparkle. The signed
   installer job proves a fresh install only, so run the
   [Sparkle staging upgrade](#sparkle-staging-upgrade) by hand.
2. Run the documentation site checks (`pnpm docs:check`) and the website's
   Playwright tests in browsers other than Chromium.

## Signed-device gate

```bash
codesign --verify --deep --strict --verbose=2 "$APP"
spctl --assess --type execute --verbose "$APP"
codesign -d --entitlements :- "$APP"
codesign -d --entitlements :- "$WIDGET"
APP_TEAM="$(codesign -dv --verbose=4 "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
HELPER_TEAM="$(codesign -dv --verbose=4 "$HELPER" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
test -n "$APP_TEAM" && test "$HELPER_TEAM" = "$APP_TEAM"
plutil -p "$HELPER_PLIST"
ls "$WIDGET" "$HELPER" "$HELPER_PLIST"
```

### Distribution

1. Download the retained candidate DMG from its exact Actions run, not a local replacement.
2. Run `spctl --assess --type open --context context:primary-signature` on the
   DMG and `spctl --assess --type execute` on the installed app.
3. Run `xcrun stapler validate` on both artifacts.
4. Install by dragging from the DMG and launch from `/Applications`.
5. Confirm the artifact hash matches the release evidence.

### Widget and App Group

1. Confirm `studio.hypertext.apps.curfew.widget` appears in `pluginkit -m -A -D`.
2. Add each supported Curfew widget from the gallery.
3. Change the schedule and verify the widget refreshes from the App Group.
4. Verify both signed production targets and profiles authorize
   `group.studio.hypertext.apps.curfew`. Curfew Dev retains the
   `group.studio.hypertext.curfew.studio.dev` group from former Studio Dev installs;
   Studio Dev is not a separate supported build.
5. Verify existing settings regenerate widget snapshots in the new group while
   canonical databases stay in Application Support. An older activity database
   still migrates from the legacy `group.studio.hypertext.curfew` path; do not
   move that historical source to the new snapshot container.

### Authenticated helper

1. Install and approve the helper in Settings; verify the UI reports a ready
   authenticated channel. Check its registration with
   `launchctl print system/studio.hypertext.curfew.daemon`.
2. Arm a short lockout and confirm the daemon-owned state file exists at
   `/Library/Application Support/Curfew/lockout-state.json`, with a root-owned
   `0755` parent directory and `0600` file.
3. Reboot during an active deadline and verify the app recovers the daemon's
   deadline.
4. Force-quit the app during a disposable lockout and verify the daemon invokes
   the one-shot `shutdown -h +1` path only after heartbeat age exceeds 90
   seconds. This intentionally powers off the sacrificial Mac.
5. Verify natural expiry and an approved override both clear daemon state.
6. Verify in-app uninstall is rejected while locked, then succeeds after
   completion and removes daemon registration before user state.
7. Reinstall, then run `scripts/uninstall.sh`; verify launchd registration and
   root-owned state are removed through `sudo`.

### Shutdown permission

Run one short lockout with Automation permission granted and one with it denied.
Granted permission must permit `System Events` shutdown. Denied permission must
leave lockout active, avoid retry churn, and point the user to System Settings.

### Product flow

1. Activate and remove a known-good Pro license.
2. Call `curfew.status` through the bundled MCP server and compare it with UI.
3. Exercise the five-minute warning through lockout.
4. Confirm override cooldown, reason length, and hold-to-confirm behavior.
5. Confirm CloudKit and Calendar UI never appears and neither engine emits
   activity in the shipping build.

For a subscription, also observe the actual signed expiry with unchanged system
time. Plus status and activation success must update on the next display-clock
cycle, including while enforcement is off or windows are closed. App-return and
wake entrypoints also reevaluate when invoked; the existing wake observers run
while enforcement is armed. A disarmed app resumes reevaluation on its display
clock or app activation. Keep the verified key and free schedule
available. Confirm a replacement lifetime/new subscription ignores the former
deadline, while restore progress, its result and errors survive expiry. Only
explicitly enabled Plus modules should stop; retained key/signature fixtures do
not establish this final signed-app behavior.

### Sparkle staging upgrade

1. Produce an older signed `0.0.x` validation build with an isolated staging feed.
2. Publish a staging appcast for the newer signed `0.0.x` candidate using the same
   EdDSA key and candidate DMG.
3. Install the older build, choose **Check for Updates…**, and complete the upgrade.
4. Verify the relaunched app is the exact signed candidate and Gatekeeper
   accepts it.
5. Complete the [upgrade handoff release gate](#upgrade-handoff-release-gate)
   for the daemon and supervisor. A replaced app alone does not prove that they
   restarted.

Run this gate by hand on a spare Mac until the shared pipeline upgrades an
older signed build (item 1 in the list above). This fresh older-build upgrade
establishes Sparkle trust and installation only. It does not establish an
owner's populated upgrade, saved credentials, licenses, schedules, permissions,
helper approval or active enforcement continuity, so keep those installed-device
journeys separate.

## CI boundary

`SMAppService` install/status behavior only becomes trustworthy on a signed app
running on a real machine.

1. In Curfew, open **Settings → Integrations** and click **Install** for the
   privileged helper.
2. Confirm the UI lands in either **Running** or **Needs approval** and does
   not fail silently.
3. Open **System Settings → General → Login Items & Extensions** and confirm:
   - Curfew's login item row appears
   - the helper approval/install row appears if macOS requires approval
4. Optional shell-side inspection:
   ```bash
   sudo launchctl print system/studio.hypertext.curfew.daemon
   ```
5. Start a lockout and verify the root-owned deadline is on disk:
   ```bash
   sudo ls -l "/Library/Application Support/Curfew/lockout-deadline.json"
   ```
6. With the login session locked, deliver a signed staging remote-lock command
   and confirm the daemon updates its root-owned deadline without waiting for
   the session to unlock:
   ```bash
   sudo ls -l "/Library/Application Support/Curfew/lockout-deadline.json"
   ```
   Do not use a shutdown command for this acceptance check.
7. Log out or reboot once and confirm:
   - Curfew relaunches as expected
   - the daemon remains installed/approved
   - helper status in Settings still reflects reality
8. Uninstall via the app (or `scripts/uninstall.sh`) and confirm the helper and
   login-item statuses return to the uninstalled state.

Treat the helper path as **not release-ready** if installation only appears to
work in-app, the LaunchDaemon never shows up in `launchctl`, or the
root-owned deadline never appears during a real lockout.

### 4. Task-scoped Chrome enforcement

Build the development extension and load `web/extension/dist/development` in
Chrome. Confirm that Chrome reports extension ID
`loammdknmfbkjnckaeeagnmakinknbck`. Launch the matching Debug app, install its
development native host, and confirm that Settings reports a fresh extension
heartbeat and a responding host.

Use a non-production Docket task for acceptance. Connect Docket, let both setup
facts become true, and enable browser enforcement. Verify an unknown top-level
page blocks before it renders. Confirm that the blocker shows the current task,
the normalized hostname, and the initial question. Exercise one challenge, one
denial, one bounded grant, expiry, a task switch, the fixed paused-session break,
and an offline host. Inspect `chrome.storage.local` and confirm that neither the
justification nor the challenge answer exists.

Disable enforcement before cleanup. Confirm that Chrome has no Curfew dynamic
rules. Then remove the matching native-host manifest and unload the extension.
The Debug screenshot fixtures prove layout only. They do not satisfy this
acceptance check. The signed release and Web Store draft must repeat the same
flow with the production identity before release.

### 5. CloudKit + push-backed sync

CloudKit requires real Apple-side provisioning plus a future signed build that
adds the iCloud and APS entitlements when `cloudSyncEnabled` is enabled.

1. Confirm the signed app entitlement dump includes:
   - `com.apple.developer.icloud-container-identifiers = iCloud.studio.hypertext.curfew`
   - `aps-environment = production`
2. Use a signed build where `cloudSyncEnabled` is intentionally enabled and a
   valid Pro license is active.
3. Launch the app on an iCloud-signed-in Mac and watch sync logs:
   ```bash
   log stream --predicate 'subsystem == "studio.hypertext.curfew" AND category == "cloudkit-sync"' --info
   ```
4. Make a settings change and confirm the CloudKit Dashboard shows activity for:
   - `Settings`
   - `Device`
   - `DeviceActivity`
   - `LockoutState`
5. On a second signed machine (or another clean validation environment signed
   into the same iCloud account), confirm:
   - the device appears in **Settings → Devices**
   - a settings mutation on machine A syncs to machine B
   - lockout/warning state handoff behaves plausibly once both devices are active

Treat CloudKit as **not release-ready** if the feature only works locally, the
record types never appear in production, or the signed build still behaves like
the entitlement/container are absent.

### 6. Final signed-app / DMG smoke test

After the feature-specific checks above, do a final sanity pass on the shipped
artifact:

```bash
xcrun stapler validate "$APP"
```

- Install from the DMG or exported app.
- Verify app launch, schedule save/load, warning → overlay transition, and
  override recovery.
- Run `Curfew.app/Contents/Resources/curfew-ctl status` and confirm the output
  matches the UI.
- Paste the Claude Desktop config from **Settings → Integrations** and confirm
  `curfew_status` responds.
- Paste a known-good Pro license and confirm only the explicitly enabled Pro
  previews in that build unlock.

## Promotion is withheld until acceptance passes

A green candidate is not permission to promote. The owner reviews the actual
evidence for the exact candidate: the signed-device gate, the distribution and
upgrade gates below, and the provider and retained-data checks in
[production promotion](production-domain-promotion.md). Only then does the owner
write the review evidence that binds the candidate's manifest digest and run
`./run release promote`. The promote job verifies that digest against the
downloaded candidate before it publishes anything, so a promotion can never ship
bytes nobody reviewed.

## Rollback

Remove the release and live appcast immediately. Restore the last known-good
appcast and DMG together so the feed never points to a missing or mismatched
asset. A helper protocol regression requires shipping a newer signed app; do
not weaken client authentication or delete active root state to roll back.

For the first release there may be no prior feed or artifact. In that case
withdraw the new feed/download links and restore the reviewed unavailable state,
keep affected service access in maintenance, and issue a corrected newer signed
candidate after acceptance. Do not restore an invented older feed, redirect a
client into an obsolete authority, or revive revoked sessions. Withdrawing an
Actions artifact requires an explicit owner decision; retention approval does
not imply it is private. Never reinstall/restart a helper or overwrite its
state as rollback during active enforcement.

## Domain migration release

Use the shared endpoint artifact and the pinned cf build/deployment commands in `domain-migration.md`. Protocol 0.0.13 is the domain-independent contract. A signed native release, verified callback associations, provider registrations, account recovery audit and production acceptance remain required; local unsigned builds do not satisfy them.

The domain migration uses the shared endpoint artifact for native and backend configuration identity. The retained release snapshot additionally binds the resolved Sparkle public key and source digests; it does not substitute its own hash for the endpoint identity. See `domain-migration.md` for preparation, activation and rollback requirements.

## Background supervisor release gate

The release maintainer must validate a signed staging candidate before shipping background recovery. Merging the source does not close this gate. The October 23 integration retains current main's Studio signing identities, development App Group, explicit schedule consent, authenticated helper maintenance, and isolated demo services.

Build Debug with `CURFEW_SERVICE_SWIFT_FLAG=CURFEW_STAGING` under company team `T95VDD3A4W`. The Xcode phase passes that flag to both the app and supervisor. Use the development app and `studio.hypertext.apps.curfew.dev.supervisor`; production uses `studio.hypertext.apps.curfew.supervisor`. Ordinary Debug launches and test hosts never register recovery automatically. The signed acceptance fixture additionally requires `CurfewAcceptanceFixture=true` in its bundle and the `--supervisor-acceptance` argument. Its stores are temporary, its service collaborators are inert, and shutdown stays disabled.

1. Register through `SMAppService.agent`. Record its status and `launchctl print gui/$(id -u)/studio.hypertext.apps.curfew.dev.supervisor`. Verify approval-required and failed-registration states in Protection settings.
2. Start before the fixture deadline with `--background`. Capture zero ordinary windows and then the lockout overlay. Quit before curfew and Force Quit during lockout. Record replacement PIDs, recovery delay, overlay restoration, and quiet startup. Concurrent opens must reuse one process; a deliberate foreground open must present the workspace.
3. After explicit staging Accessibility approval, opt in with the bundle Boolean `CurfewAcceptanceKeyboardShield` and re-sign. Verify a blocked Quit shortcut and an enabled tap after process recovery. Ordinary captures and unit hosts cannot install the tap. Inspect actual Accessibility trust and `enforcementHealth` in the local report instead of trusting a Settings checkbox.
4. Log in during lockout and physically sleep/wake across curfew on an isolated host. Verify quiet login and immediate wake evaluation. Timer or process-list mocks do not prove either event.
5. Use isolated durable stores to verify extension, snooze, override, and spent weekly-budget restoration. The temporary capture fixture does not prove persistence across native processes. Revoke Accessibility and background-service approval to verify each degraded state and recovery. Confirm the legacy agent is removed only after supervisor registration succeeds.
6. Unregister before removing state. Stop the app, wait at least 10 seconds, and verify neither app nor supervisor returns. Confirm production state and service identities remain intact. Homebrew uninstall and upgrade must unregister before quitting; refusal must abort removal.

Retain signatures, service status, state reports, PIDs, CI results, and screenshots with the candidate. The October 4 branch recorded native quiet Quit/Force Quit recovery and concurrent-launch reuse under the older development identity. That evidence does not validate the current signed identity or replace the checks above. Local unsigned UI execution on October 23 failed before runner bootstrap; isolated CI provides graphical regression evidence for the integrated source.

Roll back by unregistering the supervisor before installing the prior app. Preserve user settings and runtime JSON. A brief recovery gap remains after process termination. Deliberate service disabling and repeated process killing remain outside this version's guarantee. The optional root helper retains its existing signed deadline and release rules.

## Upgrade handoff release gate

Run this on a spare Mac with signed candidates before publishing any release that changes a helper, the app identity or signing. Unit tests use injected services and Apple-signed stand-ins, so they cannot prove launchd or Background Task Management behavior. See [app replacement](background-enforcement.md#app-replacement).

1. Install the previous public release, enable the helper and background recovery, and record `launchctl print system/studio.hypertext.curfew.daemon` and `launchctl print gui/$(id -u)/studio.hypertext.apps.curfew.supervisor`.
2. Upgrade to the candidate with Sparkle. Do not run `sudo` or restart the Mac.
3. Within five minutes, confirm both process IDs changed, `curfew-ctl status` no longer reports `enforcement_degraded`, and Settings shows background protection connected. When the previous release is 0.0.22 or older, record whether macOS asked for approval again.
4. Install a second candidate over the first with `brew upgrade --cask curfew`, and again with a manual copy. Confirm each helper restarts itself within one minute and the app does not re-register the daemon.
5. During a lockout, copy a newer signed build over the app. Confirm the daemon and supervisor keep their process IDs until the lockout ends, then restart. Record whether the daemon shut the Mac down.
6. During a lockout, run `brew upgrade --cask curfew` from a candidate that refuses removal. Confirm the upgrade aborts.
7. Copy an ad-hoc signed build over the app outside a lockout. Confirm the running daemon and supervisor keep their process IDs.

The gate is open. Merging the source does not close it.
