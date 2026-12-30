# Orchard agent guide

Orchard is one iPhone app (SwiftUI) that hosts several mini apps. See
[README.md](README.md) for what it does and how to build, install and release it.

## Layout

- `Orchard/App/` — app entry, `RootView` (dynamic tab bar), `AppRouter` (selected
  app and tab), `MiniApp`/`AppTab`, `AppSwitcher`, `AppSettings`, the single
  notification delegate, and `OrchardShortcuts`.
- `Orchard/Shared/` — code used by several mini apps: Liquid Glass, themes, app group.
- `Orchard/Settings/` — the shared Settings tab, with one page per mini app.
- `Orchard/Features/<App>/` — each mini app: `Wattery`, `BotQ` and `Emily`.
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

## BotQ rules

- Channels exist only in the app. A channel's slug (at most 32 characters) is sent as
  the message `kind`.
- `BotQFileStore.load` returns nil only when the file doesn't exist. Never treat a load
  error as empty or write over an unreadable file; only the user can set one aside.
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
