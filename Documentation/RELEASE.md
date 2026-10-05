# Release runbook

Maintainer-run steps for producing a signed Curfew build and validating the
surfaces that **cannot** be proven in ad-hoc local builds. Repo-local tests
cover the app logic; this file covers the release-only path for:

- Apple Events-backed shutdown
- WidgetKit signing + App Group reads
- `SMAppService` privileged helper install/status
- task-scoped Chrome extension and native-host acceptance
- CloudKit / push entitlements and real container access
- notarization / Gatekeeper / DMG smoke testing

Keep claims conservative: nothing below is considered complete until a
maintainer executes it on a signed build with real Apple credentials.

## One-time external setup

Use `scripts/release-checklist.md` for the full business/infrastructure setup
(Stripe, Cloudflare Worker, Sparkle, landing page, Homebrew), and
`Documentation/license-worker-bootstrap.md` for the sole reproducible issuer
path: `scripts/license-worker.mjs` renders a caller-owned config from
`web/worker/wrangler.toml.example`. Prove a separate
`curfew-license-staging.hypertext.studio` Worker with Stripe test mode before
configuring the production KV binding, secrets, or checkout. The Apple release
identifiers that must stay aligned are:

- App bundle ID: `studio.hypertext.curfew`
- Widget bundle ID: `studio.hypertext.curfew.widget`
- App Group: `group.studio.hypertext.curfew`
- CloudKit container: `iCloud.studio.hypertext.curfew`
- Privileged LaunchDaemon label: `studio.hypertext.curfew.daemon`

Before running the signed-build checks below, make sure these external
prerequisites exist:

1. **Apple signing + notarization credentials**
   - `APPLE_TEAM_ID`
   - `APPLE_CERTIFICATE`
   - `APPLE_CERTIFICATE_PASSWORD`
   - `APPLE_API_ISSUER`
   - `APPLE_API_KEY_ID`
   - `APPLE_API_PRIVATE_KEY`

2. **CloudKit / push-backed Pro sync** (optional until the feature is enabled)
   - Provision `iCloud.studio.hypertext.curfew`.
   - Promote the production schema before release.
   - Expect the signed app to create/use these record types:
     - `Settings`
     - `Device`
     - `DeviceActivity`
     - `LockoutState`
   - Only enable `cloudSyncEnabled` in a shipping build after the signed-build
     verification below passes.

3. **Release entitlements**
   - The conservative v0.1 `Curfew/Curfew-Release.entitlements` carries:
     - `com.apple.security.automation.apple-events = true`
     - `com.apple.security.application-groups = group.studio.hypertext.curfew`
   - It deliberately omits iCloud and `aps-environment` while CloudKit and
     push-backed sync are disabled. Reintroduce and validate those entitlements
     only in the release that enables `cloudSyncEnabled`.
   - `CurfewWidget/CurfewWidget.entitlements` must continue to carry:
     - `com.apple.security.app-sandbox = true`
     - `com.apple.security.application-groups = group.studio.hypertext.curfew`

4. **Helper packaging**
   - The app bundle must contain:
     - `Curfew.app/Contents/Resources/curfew-daemon`
     - `Curfew.app/Contents/Library/LaunchDaemons/studio.hypertext.curfew.daemon.plist`
   - The plist must keep `BundleProgram = Contents/Resources/curfew-daemon`.
   - The Xcode bundle phase must sign `curfew-ctl`, `curfew-mcp`, and
     `curfew-daemon` with `EXPANDED_CODE_SIGN_IDENTITY`; copying SwiftPM's
     ad-hoc linker signature into `Contents/Resources` is not sufficient.

## Build against Curfew Sync staging

Production hosts are the compile-time default. For staging acceptance, make the
isolated Debug build with the single allowlisted flag below. It selects the staging account portal,
OAuth issuer/resource, sync API, MCP resource, and daemon command JWKS together;
the bundle phase forwards the same flag to every embedded SwiftPM executable.
Staging also uses a separate account-encryption Keychain service, so acceptance
testing cannot read or overwrite production account keys. The Debug app installs
`studio.hypertext.curfew.dev.daemon`, and its root-owned state lives under
`/Library/Application Support/Curfew (Dev)`.

```bash
xcodebuild build \
  -project Curfew.xcodeproj \
  -scheme Curfew \
  -configuration Debug \
  -destination 'platform=macOS' \
  CURFEW_SERVICE_SWIFT_FLAG=CURFEW_STAGING
```

The build hard-fails if `CURFEW_STAGING` is combined with Release, if the helper
plist does not match the app flavor, or if the flag has any other value. A
staging build therefore cannot be archived as Curfew or replace the production
LaunchDaemon. `CURFEW_STAGING` also exposes the shipping MCP and privileged-helper
controls in Debug so this build can complete the documented enrollment and
remote-lock acceptance path; an ordinary Debug build keeps deferred modules off.

## Build a local signed release candidate

The CI release workflow uses the same archive/export path shown here. Running it
locally is the fastest way to validate shutdown/widget/helper/CloudKit behavior
before pushing a tag.

```bash
TEAM_ID="<your 10-character Apple team id>"
ARCHIVE_PATH="$PWD/build/Curfew-Release.xcarchive"
EXPORT_PATH="$PWD/build/release-export"
EXPORT_PLIST="$PWD/build/ExportOptions.plist"

rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH" "$EXPORT_PLIST"

xcodebuild archive \
  -project Curfew.xcodeproj \
  -scheme Curfew \
  -configuration Release \
  -destination 'platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" \
  DEVELOPMENT_TEAM="$TEAM_ID"

cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
</dict>
</plist>
EOF
```

Then export:

```bash
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST"
```

At that point the signed app should live at:

```bash
APP="$EXPORT_PATH/Curfew.app"
WIDGET="$APP/Contents/PlugIns/CurfewWidget.appex"
HELPER="$APP/Contents/Resources/curfew-daemon"
HELPER_PLIST="$APP/Contents/Library/LaunchDaemons/studio.hypertext.curfew.daemon.plist"
```

## Inspect the signed artifact before UI testing

Run these checks first so entitlement or packaging regressions are caught before
you start clicking through the app:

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

From the entitlement dumps, confirm:

- **App (v0.1)**: Apple Events automation and the App Group are present; iCloud
  and `aps-environment` are absent while CloudKit sync is disabled.
- **Widget**: sandbox + the same App Group are present.
- **Helper plist**: `Label = studio.hypertext.curfew.daemon` and
  `BundleProgram = Contents/Resources/curfew-daemon`.

If any of those are missing, stop there and fix signing/project settings before
trusting any manual smoke test result.

## Signed-build validation checklist

### 1. Shutdown (Apple Events)

Only the signed Release build carries the Apple Events entitlement, so this
check must be run from the exported app or notarized DMG install.

1. Install or copy the signed app to `/Applications/Curfew.app`.
2. Launch Curfew and open **Settings → Enforcement**.
3. Confirm the auto-shutdown controls are visible. (Debug/ad-hoc builds should
   keep them hidden.)
4. Set a short shutdown delay and move curfew a few minutes into the future.
5. Wait for lockout:
   - the lockout screen should show the shutdown countdown first
   - then Curfew should request a shutdown through `System Events`
6. If macOS prompts for Automation approval, grant Curfew permission to control
   **System Events**. If you deny/dismiss it, confirm Curfew stays locked,
   does **not** keep retrying the denied shutdown path, and shows recovery
   guidance that points to **Privacy & Security → Automation → Curfew → System Events**.
7. After the run, inspect **System Settings → Privacy & Security → Automation**
   and record whether Curfew is allowed to control System Events.

Treat this as **not release-ready** if the signed build still hides shutdown,
never prompts for Automation, or fails both attempts without an explainable OS
prompt state.

### 2. WidgetKit extension + App Group storage

The widget target is wired, but its real entitlement path only exists on the
signed Release build.

1. Confirm the extension is registered:
   ```bash
   pluginkit -m -A -D | grep -F studio.hypertext.curfew.widget
   ```
2. Add the Curfew widget from the macOS widget gallery. If it never appears,
   treat that as a signing/packaging failure.
3. Use a build where Pro/widget gating is intentionally enabled, then confirm:
   - the widget renders current phase / schedule data
   - changes in the app update the widget on the next timeline refresh
4. Confirm the shared App Group container contains the mirrored files:
   ```bash
   ls ~/Library/Group\ Containers/group.studio.hypertext.curfew/Curfew
   ```
   Expected artifacts include:
   - `widget-settings.json`
   - `activity.sqlite3`
5. While changing schedule/settings in the app, you can watch the mirroring path:
   ```bash
   log stream --predicate 'subsystem == "studio.hypertext.curfew" AND category == "widget-shared-state"' --info
   ```

Treat WidgetKit as **not release-ready** if the widget is missing from the
gallery, lacks the App Group entitlement, or never reflects shared-container
state from the signed app.

### 3. Privileged helper + login item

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
5. Start a lockout and verify the sentinel path is real on disk:
   ```bash
   ls -l "/Library/Application Support/Curfew/lockout-active"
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
work in-app, the LaunchDaemon never shows up in `launchctl`, or the sentinel
file never appears during a real lockout.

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

## Shipping a release

1. Update `MARKETING_VERSION` + `CURRENT_PROJECT_VERSION` in `Curfew.xcodeproj`.
2. Push the final commit to `main`; `just check` should already be green.
3. Tag the release: `git tag v0.0.1 && git push origin v0.0.1`
4. `.github/workflows/release.yml` will resolve the public `curfew-protocols` SPM dependency without an additional repository secret, then:
   - run `just check`
   - archive with Developer ID signing
   - notarize with `notarytool`
   - staple/build the DMG
   - upload the DMG as a GitHub Release asset
   - skip Sparkle appcast generation and upload until Sparkle is explicitly
     provisioned; the initial build has no updater UI
5. Download the GitHub Release DMG and repeat the final smoke test above on the
   actual shipped artifact before announcing the release.

The pull-request CI workflow also runs on `macos-26` so its test host matches
Curfew's macOS 26 deployment target; running it on an older macOS image cannot
execute the app or its tests. Its Debug test/build artifacts deliberately pass
unsigned build settings on the `xcodebuild` command line because fork-safe GitHub
runners have no Apple account or provisioning profile. Signed release archives,
notarization, and the distribution smoke test remain release-only steps with
explicit Apple credentials.

## Rollback

- Yank the GitHub release asset and replace it with the previous DMG.
- There is no active in-app updater in the default build today; rollback is a
  manual re-download.


## Background supervisor release gate

The release maintainer must verify a signed staging app before shipping background recovery. Use the development bundle and supervisor identity (`studio.hypertext.curfew.dev.supervisor`); never register a staging supervisor against the production bundle. Build with `CURFEW_STAGING` for both the app and bundled supervisor. Ordinary Debug builds, demo launches, and unit-test hosts never auto-register recovery. Keep destructive effects disabled and keep all fixture storage separate from real state.

1. Register the bundled LaunchAgent through `SMAppService.agent` after setup. Record the service status and `launchctl print gui/$(id -u)/studio.hypertext.curfew.dev.supervisor`. Verify approval-required and failed-registration copy before proceeding.
2. Launch in the background before the fixture deadline. Confirm no main, Settings, or restored ordinary window appears. Capture the desktop and then the lockout overlay after the deadline.
3. Quit before curfew and force-quit during lockout. Record old/new PIDs and recovery delay. Verify that the replacement stays in the background, then restores the overlay. After staging Accessibility approval, set `CurfewAcceptanceKeyboardShield` to Boolean true in the isolated staging bundle and re-sign it with the company identity. The capture fixture bypasses interception by default. The explicit opt-in works only in Debug compiled with `CURFEW_STAGING`; shutdown remains disabled. Verify a blocked Quit shortcut and both `keyboardShieldEnabled` and `enforcementHealth` in its local report after recovery.
4. Request concurrent launches and confirm one matching app instance. Confirm startup failures back off at 5, 10, 20, 40, and 60 seconds instead of spinning.
5. Log in during a lockout and wake after curfew. Verify no ordinary window opens at login and the wake callback evaluates immediately. A timer simulation does not count as a real login or wake check.
6. Relaunch after an extension, snooze, and override. Confirm the valid deadline and spent weekly uses survive. Verify expired daily grants clear without replenishing weekly uses.
7. Revoke Accessibility and disable the background service. Verify the app reports each degraded condition accurately. Re-enable approval and confirm the legacy recovery agent is retired only after the supervisor is enabled.
8. Unregister the staging supervisor before cleanup. Terminate its app and wait at least 10 seconds. Confirm neither process returns and production services/state remain intact.

Record screenshots, PIDs, signature/team identity, service status, and any unverified steps with the release artifact. A missing provisioning profile or an untested login/wake/shield scenario leaves this gate open. Roll back by unregistering the supervisor before installing the previous app. Keep the runtime JSON in place; the previous app will ignore it. Reinstall the legacy recovery guard only through the old app after the supervisor is stopped.

Homebrew uses its [early uninstall script](https://docs.brew.sh/Cask-Cookbook) to unregister through the installed app before quitting and removing it. A refusal aborts uninstall. Homebrew runs that hook during upgrade/reinstall too. Verify the replacement app registers recovery on its first launch.

### October 4, 2026 staging evidence

The signed Debug fixture used Apple Development team `T95VDD3A4W`, the development identity, isolated grant/deadline stores, and disabled shutdown and keyboard interception. Registration loaded the bundled helper through ServiceManagement. Quit replaced PID 50517 with PID 50535 before the deadline. The replacement reached lockout with zero ordinary windows and one overlay. Force Quit replaced it with PID 50669 and restored the overlay. Three launch requests returned that same PID. A deliberate foreground launch then opened the main window. Unregister removed the service, and cleanup confirmed no acceptance process returned after more than 10 seconds. The production process remained PID 26772.

Local evidence lives under `build/staging/`: the state reports, `service-registered-final.log`, `cleanup-confirmed.log`, `closed-windows.png`, and `lockout.png`. The parent `build/` directory contains `signed-acceptance-final.log`, `final-targeted-tests.log`, `completed-full-units.log`, `final-spm-tests.log`, `completed-format-check.log`, `completed-lint.log`, `completed-release-build.log`, and `completed-ui-tests.log`. Copy these ignored artifacts into the release record before cleaning the worktree.

Failing-first regressions were observed before their changes. The final targeted run passed 39 tests across seven suites. The full app unit run passed 799 tests across 143 suites. SwiftPM passed 53 tests across 11 suites. SwiftFormat reported zero required changes, and strict SwiftLint reported zero violations. Homebrew's real uninstall dispatcher passed ordering, upgrade, and refusal tests against an isolated command sink. Debug and Release builds passed with bounded build jobs and test signing; the Release bundle passed strict signature verification. These build results do not prove production provisioning or notarization.

This run does not close the release gate. The test certificate build omitted App Group entitlements because this machine lacks the matching provisioning profile. Login, physical wake, real keyboard shielding, approval refusal/revocation, and production provisioning still need acceptance. Gatekeeper killed the XCUITest runner before bootstrap, so UI automation remains unverified despite the signed staging runtime evidence. Staging initially installed its development browser host before the fixture isolation fix; cleanup removed that owned route and preserved the leaked manifest in `build/staging/leaked-dev-browser-manifest.json`. The prior development routing path could not be recovered. Production browser state was untouched.

### Development signing follow-up

The release maintainer must use the company team when validating staging. On October 4, 2026, authenticated automatic provisioning rejected `group.studio.hypertext.curfew` under company team `T95VDD3A4W`. Debug requested that production container even though its WidgetKit feature is disabled and its runtime uses development storage. Debug now omits the unused permission. Release retains its existing container identity; changing that identity requires a separate data-migration decision.

The new permission regression failed before the entitlement edit. The subsequent company-team Debug build succeeded with automatic signing and the declared entitlements. Its log is `build/provisioned-build-green.log`. Use `DEVELOPMENT_TEAM=T95VDD3A4W CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY='Apple Development' -allowProvisioningUpdates` for this local validation. Do not strip Release entitlements to claim production readiness. Reverting the Debug permission removal restores the provisioning conflict; it does not affect production data.

The follow-up full unit run passed 800 tests across 144 suites with those declared Debug entitlements. SwiftFormat and strict SwiftLint passed again. The background XCUITest also passed and exported its screenshots to `build/staging/ui-attachments/`; the result bundle is `build/ProvisionedBackgroundUI.xcresult`. This closes the earlier UI-runner bootstrap gap. Its desktop capture includes an existing production window; the staging process itself has zero ordinary windows. Use the exported `curfew-background-lockout` attachment for visual proof. Later inspection found that `build/staging/lockout.png` captured an unrelated foreground window, so that desktop image does not prove a visible overlay. The native state reports still prove the overlay count and process recovery. The maintainer authenticated the Accessibility picker, but the live staging process still reported denied access. This UI result does not prove real keyboard shielding.

The staging rebuild also passed with its declared entitlements. The repeated native acceptance run replaced PID 61813 with PID 61825 after Quit, reached lockout with zero ordinary windows, and replaced PID 61825 with PID 63386 after Force Quit. Three concurrent launch requests reused PID 63386. Foreground reopen and unregister cleanup passed. Production remained PID 26772, and the development Chrome host manifest stayed absent. The log is `build/signed-acceptance-declared-entitlements.log`. The build log is `build/staging-declared-entitlements-build.log`.

Production distribution remains blocked: the local keychain has no Developer ID Application identity, the `curfew-notary` keychain profile is missing, and GitHub currently has none of the Apple signing/notarization secrets required by the release workflow. Creating a release tag would trigger publishing without those credentials. Resolve the production App Group ownership and distribution credentials before tagging.

### Keyboard acceptance follow-up

The release maintainer must finish the effective Accessibility grant before treating the shield as verified. The opt-in fixture's live report recorded `degradedNoAccessibility`, `keyboardShieldActive=false`, and `keyboardShieldEnabled=false` for PID 79797. Its overlay still reached lockout with zero ordinary windows. The acceptance harness stopped after 40 seconds, unregistered recovery, and terminated the fixture. Production remained PID 26772. Evidence lives in `build/signed-keyboard-acceptance.log` and `build/staging/keyboard-denied-state.json`.

The picker entry was not sufficient evidence of trust. Only the development identity's stale Accessibility records were reset. The isolated bundle now uses the display name `Curfew Acceptance` to avoid confusing it with production. macOS then locked, preventing the UI tool from completing the new grant. Blocked Quit, restored tap, login, and physical wake acceptance remain pending. No production Accessibility record was reset.

The fixture exception also requires the background acceptance scenario. The ordinary-capture regression failed before that restriction, and the reviewer confirmed that ordinary lockout/reel captures cannot acquire a tap through the opt-in. Release and test hosts cannot honor the fixture exception. Roll back this validation switch by removing `CurfewAcceptanceKeyboardShield` from the staging bundle and re-signing it; the ordinary background recovery implementation stays unchanged.

The final unit run passed 801 tests across 145 suites (`build/shield-scoped-units.log`). The ordinary background UI test passed again (`build/shield-background-ui.log`). SwiftFormat and strict SwiftLint passed. The final company-signed staging build passed with declared entitlements and no new actor-isolation warning (`build/shield-final-staging-build.log`). Five native checks of the actual guard with launch arguments, environment, and bundle metadata passed (`build/keyboard-policy-check/results.json`); these checks installed no tap. Release compiled and passed deep strict signature verification with development signing and the App Group entitlement override (`build/shield-release-build.log`). That Release result still does not prove distribution provisioning.

Signed grant/budget restoration and background-service approval refusal/revocation also remain pending. Automated runtime-state and service-status regressions cover those behaviors, but the capture fixture uses temporary stores and cannot substitute for their signed acceptance. Preserve all evidence before removing `build/`.
