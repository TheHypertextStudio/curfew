# Setting up work blocks on a Mac

This checklist turns on work blocks for one person on one Mac: a Docket task
starts a block, Chrome enforces the block's sites, and other apps and browsers
stay in the background until the task ends. Steps marked "you" need the
owner's own hands, because macOS, Chrome or Docket asks the person directly.
The rules each step relies on are in `Documentation/work-blocks.md`.

1. Install the signed build. Put `Curfew Dev.app` (or `Curfew.app` for
   production) in `/Applications` and open it once, following
   `Documentation/development-builds.md` when it replaces an older install.
2. Finish setup (you). Complete Getting Started so the schedule exists and
   Curfew arms. Work blocks never run before setup finishes.
3. Allow Accessibility (you). System Settings → Privacy & Security →
   Accessibility → turn on Curfew. Curfew uses it to minimize a Chrome window
   from a profile without the extension; without it, Curfew hides all of
   Chrome instead.
4. Connect Docket (you). Settings → Integrations → Docket → Connect Docket,
   then approve the `work:read` consent in the browser.
5. Check the native host. Curfew installs Chrome's native-messaging manifest
   when it starts. The Native host row in the same panel shows whether it is
   installed.
6. Load the extension in every Chrome profile you work in (you). Open
   `chrome://extensions`, turn on Developer mode, choose Load unpacked and pick
   `web/extension/dist/development` after `pnpm --filter @curfew/chrome-extension
   build:development`. The Chrome extension heartbeat row turns healthy once a
   profile answers. A packaged build installs from the Chrome Web Store
   instead. Profiles without it are minimized during a block.
7. Turn on enforcement. Settings → Integrations → turn on Limit Chrome during
   work. The switch stays disabled until Docket and Chrome have each answered
   once.
8. Save a profile. Settings → Work blocks → Add profile. Name it after the
   word your Docket tasks use, add the apps the work needs and the sites,
   one per line. Mark one profile as the default.
9. Choose your password manager. Settings → Work blocks → Always open →
   Choose, so it stays open in every block.
10. Check it. Start a Docket task. Within five seconds Settings → Work blocks
    shows it under Now, an unlisted site in Chrome shows Curfew's blocker
    before it loads, and Safari hides when opened. Finish the task in Docket;
    within 30 seconds the block ends and every site and app opens again.
