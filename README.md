# Orchard

One iPhone app that hosts several small ones. Pick an app from the menu at the top
left and the tab bar changes to match. Settings are shared in one place.

| App | What it does |
|---|---|
| **Wattery** | Tracks water intake, with history, stats, smart reminders and Apple Health sync |
| **BotQ** | Reads bot inboxes on a hermes-botq server, and collects messages into channels to send to them |

Both add actions to the Shortcuts app.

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

Each [release](../../releases) has an `.ipa`. It has no Apple signature, so install it
with a tool that signs it with your Apple ID, such as AltStore or Sideloadly.

## Publish a release

Push a version tag:

```sh
git tag v0.1.0
git push origin v0.1.0
```

The Release workflow runs the tests, builds the IPA with that version, and attaches it
to a new GitHub release.

## Contributing

See [AGENTS.md](AGENTS.md) for the code layout and conventions.
