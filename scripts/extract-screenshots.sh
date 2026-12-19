#!/usr/bin/env bash
# Usage: extract-screenshots.sh [testCaptureName]
#
# The test may also come from CURFEW_CAPTURE_TEST; the argument wins.
#
# CI / debug screenshot tier. Runs the MarketingCaptureTests UI tests to a
# fixed result bundle, then exports their screenshot attachments into
# build/screenshots/ as curfew-<scenario>.png. Unlike the local
# `capture-marketing.sh`, this path needs no Screen Recording permission — it
# uses XCUIScreen.screenshot(), so it works on headless GitHub runners.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUNDLE="$ROOT/build/screenshots.xcresult"
RAW="$ROOT/build/screenshots-raw"
OUT="$ROOT/build/screenshots"

# Keep the accepted selectors explicit so a typo cannot produce a zero-test
# pass. scripts/extract-screenshots.test.mjs fails when this list drifts from
# the tests MarketingCaptureTests declares, including its extensions in other
# files.
selected_test="${1:-${CURFEW_CAPTURE_TEST:-}}"
case "$selected_test" in
    "") capture_target="CurfewUITests/MarketingCaptureTests" ;;
    testCaptureCriticalStateMatrix | testCaptureWorkspaceMatrix | \
        testCaptureDistinctSettingsStates | testCaptureDistinctWorkspaceStates | \
        testCaptureOverlays | testCaptureOverrideContrast | testCaptureSettingsMatrix | \
        testCaptureMenuBar | testCaptureSetupWalkthrough | \
        testCaptureAStateConsistencyAccountHelper | \
        testCaptureAStateConsistencyAccountOffline | \
        testCaptureAStateConsistencyAccountSignIn | \
        testCaptureAStateConsistencyAccountUnavailable | \
        testCaptureAStateConsistencyAccountUpdate | \
        testCaptureAStateConsistencyExhaustedRequest | \
        testCaptureAStateConsistencyMalformedRequest | \
        testCaptureAStateConsistencyOffLocked | \
        testCaptureAStateConsistencySetupPermission | \
        testCaptureAStateConsistencySetupReview)
        capture_target="CurfewUITests/MarketingCaptureTests/$selected_test" ;;
    *) echo "Invalid capture test: ${selected_test}" >&2; exit 2 ;;
esac

echo "==> Pre-building bundled CLI tools"
swift build --package-path CurfewKit -c release --jobs 2 --product curfew-ctl --product curfew-mcp --product curfew-daemon

rm -rf "$BUNDLE" "$RAW"
mkdir -p "$OUT"
rm -f "$OUT"/curfew-*.png

echo "==> Running $capture_target"
status=0
xcodebuild_arguments=(
    test
    -project Curfew.xcodeproj
    -scheme Curfew
    -testPlan CurfewCaptures
    -configuration Debug
    -destination 'platform=macOS'
    -derivedDataPath build
    "-only-testing:$capture_target"
    -parallel-testing-enabled NO
    -jobs 2
    -resultBundlePath "$BUNDLE"
)
if [[ -n "${CURFEW_XCODEBUILD_SETTINGS:-}" ]]; then
    read -r -a ci_xcodebuild_settings <<< "$CURFEW_XCODEBUILD_SETTINGS"
    xcodebuild_arguments+=("${ci_xcodebuild_settings[@]}")
fi
xcodebuild "${xcodebuild_arguments[@]}" || status=$?
if (( status != 0 )); then
    exit "$status"
fi

echo "==> Exporting attachments from result bundle"
xcrun xcresulttool export attachments \
    --path "$BUNDLE" \
    --output-path "$RAW"

# The exporter writes opaque filenames plus a manifest mapping each to the
# `suggestedHumanReadableName` we set in the test (curfew-<scenario>). Rename
# to those stable names so the landing page / docs can reference them.
echo "==> Renaming to stable scenario names"
python3 - "$RAW" "$OUT" <<'PY'
import json, os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
manifest_path = os.path.join(raw, "manifest.json")
if not os.path.exists(manifest_path):
    print("    !! no manifest.json found; leaving raw exports in place")
    sys.exit(1)
with open(manifest_path) as f:
    manifest = json.load(f)
# XCUITest appends "_<index>_<uuid>.png" to our attachment name — strip it
# back to the clean "curfew-<scenario>.png".
suffix = re.compile(r"_\d+_[0-9A-Fa-f-]{36}(?=\.png$)")
count = 0
for entry in manifest:
    for att in entry.get("attachments", []):
        exported = att.get("exportedFileName")
        name = att.get("suggestedHumanReadableName") or exported or ""
        # Only our scenario screenshots — skip the auto session recording.
        if not name.startswith("curfew-"):
            continue
        src = os.path.join(raw, exported) if exported else None
        if not src or not os.path.exists(src):
            continue
        clean = suffix.sub("", name)
        if not clean.lower().endswith(".png"):
            clean += ".png"
        shutil.copyfile(src, os.path.join(out, clean))
        count += 1
print(f"    exported {count} screenshot(s) to {out}")
if count == 0:
    sys.exit("No verified screenshots were exported")
PY

echo "==> Done. Screenshots in $OUT"
ls -1 "$OUT"/*.png 2>/dev/null || echo "(no PNGs produced)"

exit "$status"
