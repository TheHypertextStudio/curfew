#!/usr/bin/env bash
#
# Curfew uninstaller — removes every bit of local state Curfew writes.
#
# Paired with `UninstallCoordinator.swift`: both clean the same five
# locations so a user who never launches the app (CLI-only install, or
# installed and never opened) can still get a clean removal.
#
# Usage:
#   bash scripts/uninstall.sh          # interactive, confirms before each step
#   bash scripts/uninstall.sh --force  # skip confirmation
#   bash scripts/uninstall.sh --development --app-bundle /path/to/Curfew.app
#
# The /Applications/Curfew.app bundle is intentionally left for the user
# to drag to the Trash — matches macOS convention and avoids sudo prompts.

set -euo pipefail

FORCE=0
DEVELOPMENT=0
APP_BUNDLE=""
while (( $# )); do
  case "$1" in
    --force|-f) FORCE=1; shift ;;
    --development) DEVELOPMENT=1; shift ;;
    --app-bundle)
      [[ $# -ge 2 ]] || { printf '%s\n' "--app-bundle needs a path." >&2; exit 64; }
      APP_BUNDLE="$2"; shift 2 ;;
    *) printf '%s\n' "Unknown argument: $1" >&2; exit 64 ;;
  esac
done

confirm() {
  if (( FORCE == 1 )); then return 0; fi
  read -r -p "$1 [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

say() { printf '%s\n' "$1"; }

IDENTIFIER="studio.hypertext.curfew"
DISPLAY_SUFFIX=""
if (( DEVELOPMENT == 1 )); then
  IDENTIFIER="studio.hypertext.curfew.dev"
  DISPLAY_SUFFIX=" (Dev)"
fi
APP_BUNDLE="${APP_BUNDLE:-/Applications/Curfew${DISPLAY_SUFFIX}.app}"
AGENT_PLIST="$HOME/Library/LaunchAgents/studio.hypertext.curfew.lockdown.plist"
APP_SUPPORT="$HOME/Library/Application Support/Curfew${DISPLAY_SUFFIX}"
SHARED_SUPPORT="$HOME/Library/Group Containers/group.${IDENTIFIER}/Curfew"
CACHES="$HOME/Library/Caches/${IDENTIFIER}"
PREFS="$HOME/Library/Preferences/${IDENTIFIER}.plist"

say "→ Curfew${DISPLAY_SUFFIX} uninstall"
say ""

# SMAppService owns the bundled agent's registration, so deleting its files
# cannot replace unregistering through the matching app bundle.
if ! confirm "Disable background recovery before removing local state?"; then
  say "Uninstall canceled. Curfew's local state remains intact."
  exit 0
fi
if [[ ! -f "$APP_BUNDLE/Contents/Info.plist" ]]; then
  say "Cannot unregister background recovery: the app bundle is missing at $APP_BUNDLE." >&2
  exit 1
fi
BUNDLE_IDENTIFIER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist")
if [[ "$BUNDLE_IDENTIFIER" != "$IDENTIFIER" ]]; then
  say "Refusing to uninstall $IDENTIFIER through a $BUNDLE_IDENTIFIER bundle." >&2
  exit 1
fi
BUNDLE_EXECUTABLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_BUNDLE/Contents/Info.plist")
if ! "$APP_BUNDLE/Contents/MacOS/$BUNDLE_EXECUTABLE" --unregister-background-service; then
  say "Background recovery could not be disabled. Curfew's local state remains intact." >&2
  exit 1
fi
say "  disabled: background recovery for $IDENTIFIER"

# 1. LaunchAgent — unload first so launchd doesn't respawn the app
#    between the unload and the plist removal.
if (( DEVELOPMENT == 0 )) && [[ -f "$AGENT_PLIST" ]]; then
  if confirm "Unload and remove LaunchAgent at $AGENT_PLIST?"; then
    /bin/launchctl unload "$AGENT_PLIST" 2>/dev/null || true
    rm -f "$AGENT_PLIST"
    say "  removed: $AGENT_PLIST"
  fi
else
  say "  (no LaunchAgent to remove)"
fi

# 2. Application Support — MCP request queue, Unix socket, legacy local files.
if [[ -d "$APP_SUPPORT" ]]; then
  if confirm "Remove application support directory $APP_SUPPORT?"; then
    rm -rf "$APP_SUPPORT"
    say "  removed: $APP_SUPPORT"
  fi
else
  say "  (no application support directory)"
fi

# 3. Shared group-container storage — activity SQLite + widget settings snapshot.
if [[ -d "$SHARED_SUPPORT" ]]; then
  if confirm "Remove shared storage directory $SHARED_SUPPORT?"; then
    rm -rf "$SHARED_SUPPORT"
    say "  removed: $SHARED_SUPPORT"
  fi
else
  say "  (no shared storage directory)"
fi

# 4. Caches — bundle-ID keyed, OS-created.
if [[ -d "$CACHES" ]]; then
  if confirm "Remove caches directory $CACHES?"; then
    rm -rf "$CACHES"
    say "  removed: $CACHES"
  fi
else
  say "  (no caches directory)"
fi

# 5. UserDefaults — schedule, budgets, license key, settings.
if [[ -f "$PREFS" ]]; then
  if confirm "Clear preferences at $PREFS?"; then
    /usr/bin/defaults delete "$IDENTIFIER" 2>/dev/null || true
    rm -f "$PREFS"
    say "  removed: $PREFS"
  fi
else
  say "  (no preferences file)"
fi

say ""
if [[ -d "$APP_BUNDLE" ]]; then
  say "→ The app bundle is still at $APP_BUNDLE."
  say "  Drag the app to the Trash to finish removing it:"
  say "    open -R $APP_BUNDLE"
else
  say "→ No app bundle found at $APP_BUNDLE. Uninstall is complete."
fi
