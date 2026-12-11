# Curfew task runner.
#
# Local development conveniences. The checks, builds and releases that CI runs
# come from the shared Studio pipeline through `./run` (see
# Documentation/RELEASE.md); these recipes never replace it.
#
# Run `just --list` to see every available recipe.

project := "Curfew.xcodeproj"
scheme := "Curfew"
destination := "platform=macOS"
# Optional command-line Xcode build settings for CI-only validation (for
# example, unsigned fork-safe builds). Local developer commands remain signed.
xcodebuild_settings := env_var_or_default("CURFEW_XCODEBUILD_SETTINGS", "")

# Default recipe when no target is given: the same checks CI runs.
default: check

# -----------------------------------------------------------------------
# Tests
# -----------------------------------------------------------------------

# Full unit-test suite on macOS.
test:
    mkdir -p build
    rm -rf build/CurfewTests.xcresult
    xcodebuild test \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -destination '{{ destination }}' \
        -only-testing:CurfewTests \
        -resultBundlePath build/CurfewTests.xcresult {{ xcodebuild_settings }}

# Full UI-test suite. Heavier; kept separate from `just test`.
test-ui:
    xcodebuild test \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -destination '{{ destination }}' \
        -testPlan CurfewUITests {{ xcodebuild_settings }}

# Run one test case or method (e.g. `just test-one ActivityStoreTests` or

# `just test-one ActivityStoreTests/appendAndFetch`).
test-one target:
    xcodebuild test \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -destination '{{ destination }}' \
        -only-testing:CurfewTests/{{ target }}

# Run the full unit suite with code coverage enabled. Writes the
# xcresult bundle to `build/Coverage.xcresult` and prints the
# per-target line-coverage summary. Pass `--verbose` to the script
# for the full breakdown; use `xcrun xccov view build/Coverage.xcresult`
# directly for machine-readable JSON.
test-coverage:
    mkdir -p build
    rm -rf build/Coverage.xcresult
    xcodebuild test \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -destination '{{ destination }}' \
        -only-testing:CurfewTests \
        -enableCodeCoverage YES \
        -resultBundlePath build/Coverage.xcresult
    xcrun xccov view --report build/Coverage.xcresult

# -----------------------------------------------------------------------
# Build
# -----------------------------------------------------------------------

# Debug build.
build:
    xcodebuild build \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -configuration Debug \
        -destination '{{ destination }}' {{ xcodebuild_settings }}

# Release build. Does not sign or notarize; the shared pipeline's candidate job does.
build-release:
    xcodebuild build \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -configuration Release \
        -destination '{{ destination }}' {{ xcodebuild_settings }}

# -----------------------------------------------------------------------
# Run
# -----------------------------------------------------------------------

# Kill any running Curfew process immediately.
kill:
    pkill -x Curfew || true

# Build Debug and launch the app locally for development.
dev:
    xcodebuild build \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -configuration Debug \
        -destination '{{ destination }}' \
        -derivedDataPath build
    just kill
    open -n "build/Build/Products/Debug/Curfew Dev.app"

# -----------------------------------------------------------------------
# Capture (marketing + debug screenshots / video)
# -----------------------------------------------------------------------

# CI / debug screenshots via XCUITest. Needs no Screen Recording permission,
# so it also works on headless runners. Pass an optional test target (e.g.
# `just capture testCaptureWorkspaceMatrix`). Output: build/screenshots/*.png.
capture target="":
    scripts/extract-screenshots.sh {{ target }}

# Local high-fidelity marketing stills (per-window, with shadow) via
# `screencapture`. Requires Screen Recording permission for the terminal.
# Output: build/screenshots/*.png.
capture-hero:
    scripts/capture-marketing.sh

# Local walkthrough video of the lockout overlay. Requires Screen Recording
# permission. Pass a duration in seconds (default 18). Output:
# build/screenshots/curfew-reel.mov.
capture-video seconds="18":
    scripts/capture-video.sh {{ seconds }}

# Headless SwiftUI snapshots of the main-window destinations and every beat
# of the stage (dusk, the night, Sunrise and the evening). Renders via
# in-process NSWindow frames in a plain unit test — no UI-test runner, no Screen Recording,
# no desktop takeover, CI-friendly. Output: build/screenshots/curfew-*.png.
snapshot:
    swift build --package-path CurfewKit -c release --product curfew-ctl --product curfew-mcp --product curfew-daemon
    xcodebuild test \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -configuration Debug \
        -destination '{{ destination }}' \
        -derivedDataPath build \
        -only-testing:CurfewTests/DestinationSnapshotTests \
        -only-testing:CurfewTests/HorizonSnapshotTests \
        -only-testing:CurfewTests/LockSnapshotTests \
        -only-testing:CurfewTests/SunriseSnapshotTests \
        -only-testing:CurfewTests/StageSnapshotTests

# The web monorepo lives in `web/` (pnpm + Turborepo), kept separate so it can be
# extracted into its own repo. These recipes drive it from the repo root.

# Start backend and extension development through the existing web workspace.
# (`dev` is the Swift app; this is the web side.) Ctrl+C stops them.
web:
    cd web && pnpm dev

# Typecheck the TS packages through Turbo — cached, so a no-change re-run is
# instant (`>>> FULL TURBO`).
web-typecheck:
    cd web && pnpm typecheck

# Preview the marketing Worker through the shared native staging configuration.
landing:
    pnpm build
    pnpm preview:worker

# Serve the native Astro output without the Worker proxy or live reload.
# The frontend dependencies must already be installed to build it.
landing-static port="8765":
    @echo "→ http://localhost:{{ port }}"
    @open "http://localhost:{{ port }}" >/dev/null 2>&1 || true
    pnpm --dir landing build
    python3 -m http.server {{ port }} --directory landing/dist --bind 127.0.0.1

# -----------------------------------------------------------------------
# Localization
# -----------------------------------------------------------------------

# Export the String Catalog to an XLIFF bundle for translator round-trips.
# Swift → XLIFF happens in the Xcode build (STRING_CATALOG_GENERATE_SYMBOLS
# auto-extracts); this recipe wraps `xcodebuild -exportLocalizations` so
# the output lives in `localization/` for version control.
xliff:
    mkdir -p localization
    xcodebuild -exportLocalizations \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -localizationPath localization \
        -exportLanguage en

# -----------------------------------------------------------------------
# Git hooks
# -----------------------------------------------------------------------

# Symlink repo-managed hooks into .git/hooks so they fire on commit.
install-hooks:
    ln -sf ../../scripts/hooks/commit-msg .git/hooks/commit-msg
    chmod +x .git/hooks/commit-msg

# -----------------------------------------------------------------------
# Composite gates
# -----------------------------------------------------------------------
# The exact checks CI runs for every component: SwiftFormat and SwiftLint with
# the shared configuration, the default test plan, and each component's build.
check:
    ./run check

# -----------------------------------------------------------------------
# Cleanup
# -----------------------------------------------------------------------

# Wipe DerivedData for this project and local release artefacts.
clean:
    rm -rf release build
    xcodebuild clean \
        -project {{ project }} \
        -scheme {{ scheme }} \
        -allowProvisioningUpdates \
        -configuration Debug \
        -destination '{{ destination }}'
