# Commit conventions

Curfew follows the Studio commit policy from
[release-engineering](https://github.com/TheHypertextStudio/release-engineering/blob/main/docs/standard.md#formatting-hooks-and-commits).
The commit-msg hook that `./run setup` installs checks each message, and CI runs
`./run commits` over every pull request and every push to `main`.

## Format

```
type(scope): Subject
<blank line>
body
<blank line>
Co-Authored-By: …
```

- **Type**: `feat`, `fix` or `chore`. A `chore` needs a body that explains the
  maintenance and why it matters.
- **Subject**: what changed for the person using Curfew, in sentence case. A
  `feat` or `fix` names no files, code or frameworks.
- **Body**: a short changelog entry for the person using Curfew.

## Scopes

The scopes are registered under `commit_scopes` in `studio.yaml`, and the hook
rejects any other scope.

| Scope         | What it covers                                                          |
| ------------- | ----------------------------------------------------------------------- |
| `app`         | The Mac app's windows, settings, onboarding and everyday behavior       |
| `ci`          | The pipeline that checks, builds and releases every change              |
| `docs`        | The guides, runbooks and release notes                                  |
| `dx`          | The tools and setup people use to work on Curfew                        |
| `enforcement` | The warnings, lockout gate, Sunrise and shutdown that hold the boundary |
| `license`     | Curfew Plus licensing, purchase and the license service                 |
| `mcp`         | The assistant connection through the local MCP server                   |
| `sync`        | Curfew Sync between Macs and the coordinator                            |
| `ui`          | How Curfew's screens look and respond                                   |
| `widget`      | The Curfew widget                                                       |

To add a scope, add it to `commit_scopes` in `studio.yaml` in the same change
that first uses it.
