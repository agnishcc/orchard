# Orchard

One iPhone app that hosts several small ones. Pick an app from the menu at the top
left and the tab bar changes to match. Settings are shared in one place.

| App | What it does |
|---|---|
| **Wattery** | Tracks water intake, with history, stats, smart reminders and Apple Health sync |
| **BotQ** | Reads bot inboxes on a hermes-botq server, and collects messages into channels to send to them |
| **Emily** | Tracks EMIs on an Emily server: instalments, prepayments, accounts, stats and an activity log |
| **Ciggy** | Logs cigarettes on the iPhone, with daily and weekly counts, spending, and backups |
| **AI Usage** | Shows how much of each AI plan's limits is used, when they reset, history, and estimated cost and tokens by provider, model, tool and machine, from an ai-usage server |
| **Wallet Leak** | Keeps card numbers, expiry dates and CVVs encrypted on the iPhone, opened only with Face ID. Card designs and logos come from an Emily server |

Wattery, BotQ and Ciggy add actions to the Shortcuts app.

## Requirements

- iOS 17 or later, iPhone only
- Xcode 27 to build

## Build

Open `Orchard.xcodeproj`, choose the **Orchard** scheme and an iPhone simulator, and
run. To run on a device, set your own team under Signing & Capabilities; if the bundle
ID or app group is taken, change them there and in `Orchard/Shared/AppGroup.swift`.

Run the tests from the command line:

```sh
scripts/test.sh
```

## Install a release

Add this source to Feather, AltStore or SideStore to install Orchard and get updates:

```
https://github.com/agnishcc/orchard/releases/latest/download/apps.json
```

Or download the `.ipa` from the [latest release](../../releases/latest). It has no Apple
signature, so either way the tool signs it with your certificate or Apple ID. Apple
Health sync needs a signing profile that includes HealthKit.

## Publish a release

Push a version tag:

```sh
git tag -a v0.1.0 -m "v0.1.0"
git push origin v0.1.0
```

The Release workflow runs the tests, builds the IPA with that version, and attaches it
to a new GitHub release along with the updated source file.

## Contributing

See [AGENTS.md](AGENTS.md) for the code layout and conventions.
