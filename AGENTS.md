# Orchard agent guide

Orchard is one iPhone app (SwiftUI) that hosts several mini apps. See
[README.md](README.md) for what it does and how to build, install and release it.

## Layout

- `Orchard/App/` — app entry, `RootView` (dynamic tab bar), `AppRouter` (selected
  app and tab), `MiniApp`/`AppTab`, `AppSwitcher`, `AppSettings`, the single
  notification delegate, and `OrchardShortcuts`.
- `Orchard/Shared/` — code used by several mini apps: Liquid Glass, themes, app group, JSON files,
  SVG drawing.
- `Orchard/Settings/` — the shared Settings tab, with one page per mini app.
- `Orchard/Features/<App>/` — each mini app: `Wattery`, `BotQ`, `Emily`, `Ciggy`,
  `AIUsage` and `WalletLeak`.
- `OrchardTests/` — shell tests in `App/`, feature tests in `<App>/`.

Deployment target iOS 17.0, iPhone only, Swift 6. Bundle ID `com.orchard.ios`,
app group `group.com.orchard.ios`.

## Adding a mini app

1. Put its code in `Orchard/Features/<App>/`. All apps share one module, so prefix
   generic type names (`WatterySettings`, not `SettingsStore`).
2. Add a `MiniApp` case and its `AppTab` cases (at most four, plus Settings), then
   follow the compiler through `AppTabContent` and the accent in `RootView`.
3. Add `.appSwitcherToolbar()` to each tab's root screen, and a page to `SettingsView`.
   Pushed pages don't inherit the environment set on the page that links to them, so
   inject app-wide objects at the root and apply the app's accent to each settings page.
4. Prefix defaults keys and notification identifiers with the app name. Background work
   attaches to `RootView` so it runs whichever app is showing.
5. iOS allows one of each of these per app, so extend the existing one:
   - `AppShortcutsProvider` (`OrchardShortcuts`, at most 10 shortcuts).
   - Notification delegate (`AppNotificationDelegate`, routed by category).
   - Notification category set: `setNotificationCategories` replaces every category.
     `ReminderScheduler` sets only its own today; merge them before adding another app's.

## Saved files

`JSONFileStore.load` returns nil only when the file doesn't exist. Never treat a load
error as empty or write over an unreadable file; only the user can set one aside.

## BotQ rules

- Channels exist only in the app. A channel's slug (at most 32 characters) is sent as
  the message `kind`.
- Outbox batches are saved before sending and never changed afterwards, so the server
  can recognise a repeat. Undo one only if its first attempt was definitively rejected.
- Hermes bots are added on the first fetch only; the user adds the rest. A server
  response without `bot_type` means a Hermes bot.
- There is no built-in server address. Keep real hosts and bot names out of source,
  tests and strings.

## Emily rules

- The server is the only source of truth. Nothing but the address, token and theme is
  kept on the device, and every change is followed by a full reload.
- Amounts are `Int64` paise. Never use floating point for one, except to size a bar.
- Days and months stay as the server's text (`EmilyMonth`, `EmilyDay`). Use
  `EmilyStore.today`, not the phone's date, to decide what is due.
- Retry a create or payment with the same idempotency key and body. Drop the key once
  the server definitively refuses it, or when a payment it could replay is deleted.
- EMI edits send `expected_version`. The server ignores null for some fields, so compare
  its answer with `keptByServer` and tell the user.
- The reminder check is always a dry run; `EmilyReminderCheck` has no other setting.
- Hide or explain what a token's scopes don't allow. Never ask for `tokens:admin`.

## Ciggy rules

- Everything stays on the device. A backup file is the only way in or out.
- Each entry stores the price it was logged at, in `Int64` paise. Changing the price
  setting must never change an existing entry.
- An entry without a price is unknown, not free: leave it out of spending.
- Import merges by entry ID and never overwrites an entry or price already on the device.

## AI Usage rules

- Limits come as a percentage used. Token counts come from the logs of the computers that
  sync, so never present them as what counts against a limit.
- Providers and window labels come from the server; don't hardcode either. `AIUsageName` and
  `AIUsagePalette` only improve ones the app knows, and any other must still show.
- Cost is the server's estimate at API prices, not what a plan costs. Say so wherever it shows.
- The server's days are UTC. Build days from its hourly buckets, on the phone's calendar.
- History comes oldest first, at most 1,000 points at once, so page by `recorded_at`.
- Reading `usage` is cheap. `refresh` makes the server ask every provider, so send it only
  when the user asks. Never send `force`.
- Never ask for `tokens:admin`.

## Wallet Leak rules

- Nothing about a card leaves the device except in a backup the user exports, encrypted
  with their password.
- Designs, logos and number prefixes come from the Emily server's `resources`, never from
  this repo. Always download the whole set and match numbers on the device, so the server
  can't tell which cards are here.
- Saved bank and design IDs may be missing from the server's list. Fall back to the typed
  bank and the colour.
- Bank, card name, network, design, colour and last 4 digits show without Face ID. Everything
  else is saved only inside `sealed`. Never log it or copy it into another file.
- The key's Keychain item needs Face ID, with no passcode fallback. Never replace an
  existing key: every saved card would be lost.
- Decrypt when drawing, not into long-lived state, so that locking hides it at once. The
  add and edit form is the exception; it covers itself while locked.
- Face ID itself makes the app inactive, so an inactive phase alone doesn't mean the user left.
- Copy only through `WalletLeakClipboard`. Use made-up test numbers, never a real card's.

## Project file

`Orchard/` and `OrchardTests/` are synchronized folders, so adding, renaming or removing
files needs no edit to `project.pbxproj`. Edit it only for targets and build settings.
`Info.plist` is generated from the `INFOPLIST_KEY_*` build settings.

## Verify a change

- With Xcode: run `scripts/test.sh`. For UI changes, also run the app and check the
  affected screens, including empty and error states, dark mode and large text.
  Don't pass `CODE_SIGNING_ALLOWED=NO` to tests; it drops the app group and HealthKit
  entitlements they need.
- Without Xcode: check imports, iOS 17 availability, type signatures, observation and
  environment wiring, and Swift 6 isolation by reading. CI builds and tests every pull
  request and every push to `main` that touches the app.
- Say what was actually run. Don't claim a change builds or passes until Xcode or CI
  has shown it.

## Releases

Pushing a `v1.2.3` tag runs `.github/workflows/release.yml`, which tests, builds
`Orchard-1.2.3.ipa` with `scripts/build-ipa.sh`, and publishes a GitHub release. It also
attaches `apps.json`, the source Feather and AltStore read, from `scripts/make-source.py`. The tag
sets the version, so don't bump `MARKETING_VERSION` by hand. Tag only when asked.

## Conventions

- Keep tokens in Keychain. Never put secrets in source, docs, fixtures or logs.
- Commit subjects are short and imperative, with no conventional-commit prefix.
