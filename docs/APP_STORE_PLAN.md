# HabitLens for Mac on the Mac App Store: plan

The plan adds a third build, **AppStore**, beside Debug and Release, the way TextLens does it:
- It uses the same source, with an `APPSTORE` compile flag.
- It is sandboxed and has no updater.
- It is archived from Xcode and uploaded to App Store Connect.

The GitHub build stays as it is, with every feature.

## What changes in the App Store build

| Area | GitHub build today | App Store build | Work |
|---|---|---|---|
| Sandbox | Off (since 1.0.1, so it can replace itself) | On | New `HabitLensMac-AppStore.entitlements`: sandbox, user-selected read-only, app-scope bookmarks, network client, iCloud/CloudKit, app groups, `com.apple.security.assets.music.read-only` |
| Updates | Downloads and installs DMGs (`Mac/Suite/AutoUpdater.swift`, `UpdateController.swift`) | App Store updates them | `#if !APPSTORE` around the updater, the Check for Updates menu item and the update controls in Settings and Help |
| Safari, Messages | Read `History.db` / `chat.db` with Full Disk Access | Removed | macOS protects these files: the sandbox blocks them even with Full Disk Access, and Apple has no API for them. Hide both in Add Apps… and Settings › Apps |
| Audible | Registers with Amazon as a device and reads listening from Amazon's servers (`Mac/Audible.swift`) | Removed | It uses Amazon's private sign-in API, which review rejects (guidelines 2.5.1 and 5.2.2) |
| Settings sync | Writes `iCloud Drive/HabitLens/Settings.plist` | Moved to CloudKit | The sandbox can't reach the user's iCloud Drive folder. Save the settings as one record in the `Habits` zone, like the chart cards (`settings_charts`). Both builds can switch to it, as TextLens did |
| Background agent | launchd agent running HabitLens with `--agent` (`SMAppService.agent`) | Kept | Allowed, because the user turns it on (guideline 2.4.5). `Agent.isRunning` reads another process's arguments with `sysctl KERN_PROCARGS2`, which the sandbox blocks: replace it with a lock file in the app group container |
| ToolHUD menu hub | CFMessagePort named `32CWL275JJ.com.smanke.menuhub.*` | Kept, if tested | Sandboxed apps may use message ports whose names start with one of their app groups. Add the `32CWL275JJ.com.smanke.menuhub` group to the App Store entitlements and confirm that ToolHUD still finds it |
| Meeting minutes (Zoom, Teams) | CoreAudio process list (`kAudioHardwarePropertyProcessObjectList`) | Kept, if tested | It probably works in the sandbox, but this is unproven. If it fails, hide meetings |
| Files you pick (Scrivener, Chrome, Cotypist, FluidVoice) | Open panel plus security-scoped bookmarks | Kept | Already built for the sandbox, because 1.0.0 was sandboxed |
| Apple Music | `ITLibrary` | Kept | Needs the music entitlement above. Confirm that it reads the library inside the sandbox |
| Front-app timing, CloudKit counts, widgets, charts | | Kept | No change |
| Log, `AppleMusic.json`, settings | `~/Library/...` | The app's container | Automatic. `SandboxMigration.swift` already handles moving between the two |

## Status (2026-12-20)

Steps 1–5 are done:
- The AppStore config, its entitlements and the "HabitLensMac App Store" scheme exist.
- The updater, Safari, Messages and Audible are left out of that build. `Audible.swift` isn't compiled into it at all.
- Settings sync now goes through CloudKit in both builds. The GitHub build imports the iCloud Drive file once.
- The agent check now uses a lock file.

`HabitLens --sandbox-check` on the AppStore build passed everything:
- It runs sandboxed.
- The CoreAudio process list works, so meetings can be counted.
- It sees the agent lock.
- It reaches the ToolHUD hub port and can create its own.
- The iCloud account is available, and CloudKit reads work.
- A settings record goes out and comes back intact.
- The Music library reads (15,118 songs).

Still untested:
- The full SettingsSync adopt/upload between two Macs.
- Picking files in the sandboxed app's UI. This worked in 1.0.0.

Bundle ID decided: keep `com.smanke.HabitLensMac`. Price decided: free.

## Decisions for you

1. **Bundle ID.** Either keep `com.smanke.HabitLensMac` (one app; the GitHub and App Store copies share settings and can't both be installed), or use a new ID such as `com.smanke.HabitLensMac.appstore`. TextLens kept one ID.
2. **Universal Purchase.** One App Store listing for iPhone and Mac requires the Mac app to use the iPhone app's bundle ID, `com.smanke.HabitLens`. That means renaming the Mac target's bundle ID and moving its widget's ID, App Group and CloudKit setup. Without it, the Mac app is a separate listing.
3. **Price.** Free, like the iPhone app, or paid.
4. **What happens to Safari, Messages and Audible users** who move from the GitHub copy to the App Store copy: those counts stop on that Mac, though their past days stay in iCloud. Say so on the website and in Help.

## Steps

1. Add an `AppStore` config and entitlements file in `project.yml`, set the `APPSTORE` flag, and run `xcodegen generate`.
2. Put `#if !APPSTORE` around the updater, Safari, Messages and Audible, both in the code and in the Settings, Add Apps…, Help and About text.
3. Move settings sync to CloudKit (both builds), keeping the iCloud Drive file as a one-time import.
4. Replace the `KERN_PROCARGS2` agent check with an app-group lock.
5. Build AppStore locally (sandboxed, signed for development), then test:
   - Apple Music
   - meeting minutes
   - files you pick
   - the agent turning on and off
   - the ToolHUD menu hub
   - the widgets
   - CloudKit counts from the other apps
6. App Store Connect:
   - Create the Mac app record, or add macOS to the iPhone record under Universal Purchase.
   - Add screenshots at 2880×1800 or 1280×800, with no alpha channel.
   - Update the privacy answers (the same as the iPhone app's) and the review notes. The notes should explain the agent and that the counts come from the user's own apps.
7. Archive in Xcode with Product › Archive using the AppStore scheme. The user uploads the build and submits it.

## Risks

- **Review may ask about time tracking of other apps** (the front-app minutes). This is fine under the guidelines if the review notes explain what it does. It stays on the Mac and only counts minutes.
- **Meeting detection and Apple Music inside the sandbox** are untested. Step 5 settles both before any upload.
