# Development

Curfew is a macOS app built with Xcode. This page takes a fresh clone to a passing build and test run. Nothing here needs a Studio account, sign-in, token, or signing certificate.

## Quickstart

Install Xcode 26 and Python 3.14, which `./run` requires. The shared Studio pipeline pins every other tool (SwiftFormat, SwiftLint, Node.js and pnpm) in release-engineering's `studio/toolchains.json`, and `./run setup` installs exactly those versions.

```sh
git clone https://github.com/TheHypertextStudio/curfew
cd curfew
./run setup
./run check
```

`./run check` is the same gate pull requests run: the conformance gate, SwiftFormat in lint mode and SwiftLint in strict mode with the shared configuration, the `CurfewTests` test plan, and a build of every component. It builds without code signing, so it needs no Studio signing team. The first run downloads the pinned tools and builds the Swift packages, so it needs network access and takes several minutes.

`./run check --component app` checks only the Mac app. Run `just --list` to see the local conveniences; `just test-one ActivityStoreTests` runs a single test case and `./run acceptance --component app` runs the UI test plan, which takes over the screen.

## Running a debug build

Press ⌘R in Xcode. A debug build never locks your Mac unless you set `CURFEW_ENABLE_ENFORCEMENT=1` in the scheme's environment. A release build can lock it as soon as it launches.

## Before you push

Read [CONTRIBUTING.md](../CONTRIBUTING.md) for the workflow and style rules. Pull request checks decide formatting and tests for contributions from forks.
