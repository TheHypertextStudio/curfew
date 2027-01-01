# Curfew

Curfew locks your Mac when your work hours end and unlocks it when they start again.

![The Curfew lock screen, showing the time and when the Mac unlocks](docs/images/lock-screen.png)

- Locks every display at the end of your work hours.
- Warns you 30, 15, 5 and 1 minutes ahead, so you can save your work.
- Lets you ask for more time before the lock, up to a weekly limit.
- Lets you back in during an emergency. You write a reason and wait five minutes, and there is a weekly limit.
- Includes a [command line tool](https://thecurfew.app/docs/cli) and a local MCP server, so scripts and AI assistants can use your schedule.

Curfew is free and open source, and it works without an account.

## Status

Curfew is available for Macs with macOS 26 or later. [Curfew for Android](https://github.com/TheHypertextStudio/curfew-android) isn't released yet.

## Install

[Download Curfew](https://thecurfew.app/download), or install it with Homebrew:

```sh
brew install --cask thehypertextstudio/tap/curfew
```

The [guide](https://thecurfew.app/docs) covers schedules, exceptions and sync.

### Before you install

Curfew helps you keep a decision you already made. It isn't a security product or a parental control. You can still get past it, for example by turning off your Mac or uninstalling the app.

Curfew needs the Accessibility permission so it can block keyboard shortcuts that would dismiss the lock. Notifications are optional. So is a helper that runs as root and keeps your Mac locked if Curfew quits.

The [privacy policy](https://thecurfew.app/privacy) explains what Curfew stores and sends.

## Build

You need Xcode 26.

```sh
git clone https://github.com/TheHypertextStudio/curfew
cd curfew
open Curfew.xcodeproj
```

Debug builds don't lock your Mac by default. [Development](docs/DEVELOPMENT.md) explains how to turn that on and run the tests.

## Code

The app is written in Swift with SwiftUI.

| Folder              | Contents                                                                               |
| ------------------- | -------------------------------------------------------------------------------------- |
| `Curfew`            | The Mac app                                                                            |
| `CurfewKit`         | The Swift package with the command line tool, the MCP server and the background helper |
| `CurfewWidget`      | The widget                                                                             |
| `CurfewScreenSaver` | The screen saver                                                                       |
| `web`               | The browser extension, the license service and the user guide                          |
| `landing`           | The website, [thecurfew.app](https://thecurfew.app)                                    |

## Documentation

- [User guide](https://thecurfew.app/docs)
- [Development](docs/DEVELOPMENT.md)
- [Architecture](Documentation/ARCHITECTURE.md)
- [curfew-protocols](https://github.com/TheHypertextStudio/curfew-protocols), the data formats shared by the Curfew apps

## Contributing

Bug reports, design feedback and pull requests are welcome. Start with the [contributing guide](CONTRIBUTING.md).

Report security problems [privately on GitHub](https://github.com/TheHypertextStudio/curfew/security/advisories/new).

## License

[MIT](LICENSE)
