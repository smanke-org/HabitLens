# HabitLens setup

## Apple developer account

- **iCloud container:** `iCloud.com.smanke.HabitLens`, with CloudKit.
- **App Group (iPhone):** `group.com.smanke.HabitLens`, shared by the app and its widget.
- **App Group (Mac):** the team-prefixed `32CWL275JJ.com.smanke.HabitLens`. This needs no portal entry.
- **App IDs:** `com.smanke.HabitLens`, `com.smanke.HabitLens.Widget` and `com.smanke.HabitLensMac`. Xcode's automatic signing registers these and their profiles.

## CloudKit schema

- **Zone:** `Habits` in the private database. The apps create it when they first run.
- **Record type:** `DailyCounts`, one record per app per Mac, named `<app>_<deviceID>`.
  - `app` is a plain string: queryable, searchable and sortable.
  - `deviceID` and `deviceName` are encrypted strings.
  - `days` is encrypted bytes: JSON `{"yyyy-MM-dd": count}`, keeping 400 days.
- **App keys:** `pasteLens`, `snagAnything`, `textLens`, `toolHUD`, `aiAutoComplete`, `jumpFolder` and M3 Tracker's `m3Distance`, `m3Clicks` and `m3Keystrokes` publish their own. HabitLens for Mac publishes `scrivener`, `chrome`/`chromeSites`, `safari`/`safariSites`, `messages`, `cotypist`, `fluidVoice`, `zoom`, `teams`, and `front_<hash>` for any app timed in front.
  - `appName` is an encrypted string, set only on `front_` records. It must be deployed to Production before a release that times apps.

The schema is deployed to Production. Fields can be added to Production later, but never removed.

## Environments

- **Debug builds** use the Development database.
- **Release builds** use Production:
  - iPhone: `App/HabitLens-Release.entitlements`.
  - Mac: the Developer ID export.
- **Publishing Mac apps:** their GitHub builds always write to Production.
  - Their Debug test copies write to Development, but only when started with `HABITLENS_DEBUG_PUBLISH=1`.

## Adding a Mac app

1. Add `iCloud.com.smanke.HabitLens` to the app's iCloud containers, in every entitlements file.
2. Copy `MacPublisher/HabitPublisher.swift` and `MacPublisher/HabitRecord.swift` into the app.
3. At launch, call `HabitPublisher.shared.start(app:counts:)`.
4. Each time the app records activity, call `countsDidChange()`.
5. Add a "Show in HabitLens on iPhone" switch bound to `habitLens.publish`.

A build without the container in its entitlements never publishes.
