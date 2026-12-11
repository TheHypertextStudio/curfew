# Contributing

Bug reports, design critique, and pull requests are welcome.

## Development setup

```bash
brew install just
git clone https://github.com/TheHypertextStudio/curfew
cd curfew
./bootstrap worktree prepare
open Curfew.xcodeproj
```

Worktree preparation runs `./run setup`, which installs the pinned toolchain and
the standard Git hooks. The pre-commit hook formats staged files with
`./run format --staged` and keeps unstaged edits. The commit-msg hook checks the
message against the scopes in `studio.yaml`, and the pre-push hook checks every
commit you publish. Run `./run format` to format your working files.

The full ship-gate is `./run check`: SwiftFormat lint, SwiftLint strict, the unit-test plan and every component's build, all with the shared Studio toolchain and configuration. CI runs the same steps on every pull request. PRs must pass it before review.

## Workflow

- Open an issue before a large change to align on scope.
- Keep PRs focused — one concern per PR.
- Add or update tests for any behavior change in `CurfewKit/Sources/CurfewKit/`. UI changes don't require tests but must not break existing ones.
- `AGENTS.md` describes the TDD contract for Core modules in detail.

## Code style

The SwiftFormat and SwiftLint configuration is shared by every Studio product and lives in
[release-engineering](https://github.com/TheHypertextStudio/release-engineering) under
`studio/lint/`. This repository holds no lint or format configuration, and CI fails if
SwiftFormat would change any file or SwiftLint reports anything. Propose rule changes in
release-engineering, not here.

Key conventions:

- `@MainActor` on all types that read/write UI or AppKit state.
- `nonisolated init()` when the designated init needs no actor-isolated state.
- No comments on _what_ the code does — only _why_, when non-obvious.
- No `T?` for "collaborator might be absent" — use null-object pattern or sentinels.

## Commit messages

See [Documentation/commit-conventions.md](Documentation/commit-conventions.md).

## License

By contributing you agree that your changes will be released under the [MIT License](LICENSE).
