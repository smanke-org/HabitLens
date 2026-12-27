# HabitLens

HabitLens is a heat-map widget for iPhone and Mac that shows how you use your Mac apps, day by day. Each square is a day; the darker it is, the more you did. One widget brings together activity from these apps:

| App | What a day counts |
|---|---|
| PasteLens | pastes |
| SnagAnything | captures |
| TextLens | text captures |
| ToolHUD | launches |
| AIAutoComplete | words typed |
| JumpFolder | folder jumps |
| M3 Tracker | feet the pointer moved, clicks and keystrokes |

HabitLens for Mac also measures apps that can't send their own counts. Turn them on in its Settings:

| App | What a day counts |
|---|---|
| Scrivener | words written, from each project's writing history |
| Chrome, Safari | pages visited, or different websites |
| Messages | messages you send |
| Cotypist | words it completes |
| FluidVoice | words you dictate |
| Zoom, Microsoft Teams | minutes in meetings (while the app has the microphone open) |
| Audible | minutes listened and books finished (sign in on Amazon's page) |
| Apple Music | minutes listened, songs played and different artists heard (from your Apple Music account's recently played songs and the Music library on the Mac) |
| Any other app | minutes in front while you use the Mac (not minutes open), the only thing HabitLens can see of it |

**Why:** each app already keeps its own Activity report, but you only see it when you open that app. HabitLens puts all of them on your Home Screen and desktop, so you can see at a glance which tools you really use and how your habits change over weeks and months.

## Download

### [⬇ Download HabitLens for Mac](https://github.com/smanke-org/HabitLens/releases/latest/download/HabitLens.dmg)

1. Open `HabitLens.dmg` and drag HabitLens onto Applications.
2. Open HabitLens. It needs macOS 14 or later and your iCloud account.
3. To add the widget, Control-click the desktop, choose Edit Widgets, and search for HabitLens.

Get the iPhone app, free, on the [App Store](https://apps.apple.com/app/id6849910986).

HabitLens shows counts from these apps, as of these versions: TextLens 1.2.7, PasteLens 1.3.4, SnagAnything 1.4.0, ToolHUD 2.2.3, AIAutoComplete 1.2.0, JumpFolder 1.0.9 and M3 Tracker 1.17.1.

## Features

<p><img src="docs/images/mac-window.jpg" width="420" alt="HabitLens for Mac: heat map, widgets and charts"></p>

<p><img src="docs/images/charts.jpg" width="260" alt="Charts on iPhone, each with its own type"> <img src="docs/images/apps.jpg" width="260" alt="The last 30 days, app by app, on iPhone"> <img src="docs/images/home-widget.jpg" width="260" alt="The HabitLens widget on the iPhone Home Screen"></p>

<sub>Shown with sample data.</sub>

- **Heat-map widgets** for the iPhone Home Screen and the Mac desktop in small, medium and large sizes, plus iPhone Lock Screen widgets.
- **Chart widgets:** the Habit Chart widget shows any of the charts (where your days go, how your mix changed, streaks, this year vs last year and more) for the app, range and device you pick, in medium, large and extra-large sizes.
- **One app or all of them, one device or all of them:** choose an app and a device in the widget or the app, or see everything added up.
- **Charts you choose:** below the widgets, each chart card picks its own type, app and range: where your days go, how your mix changed, every app at a glance, this year vs last year, your week per app, streaks, what goes together, trends and more. The cards fill as many columns as the window allows, starting beside the widget previews when there is room; drag them into any order, or make one wide. Your charts, their order and their settings sync between your Macs and iPhone through iCloud.
- **Private by design:** only the numbers per day and each Mac's name go to your own iCloud, in encrypted fields. What you pasted, captured, typed, browsed, wrote or said never leaves the Mac.
- **Quick to get around on iPhone:** a jump bar under the title goes straight to any part of the page or any one chart, and Last 30 days folds away.
- **Counts from your iPhone too:** the iPhone app can count your steps (Health, kept on the iPhone: health data never goes to iCloud), timed calendar events, photos you take and reminders you complete, with their history. A "Log to HabitLens" Shortcuts action and a + button count anything else, such as water or how often you open an app.
- **Count more apps:** Add Apps… in HabitLens for Mac reads Scrivener, Chrome, Safari, Messages, Cotypist and FluidVoice from their own files (with history), counts Zoom and Teams meetings, counts Apple Music listening from your Music library, and times any other app you pick. Timed apps always show "min in front" with a clock, so time is never mistaken for work done.
- **Apple Music:** turn it on in Settings › Apps to count minutes listened, songs played and different artists heard each day. Every 10 minutes HabitLens checks two places: your Apple Music account's recently played songs, which cover streaming on your iPhone, HomePod and Macs, and the play counts in the Mac's Music library, which cover your own files. A play found in both counts once. Apple doesn't say when a recently played song was played, so it counts on the day HabitLens sees it, and only a short list is kept, so a long time with your Mac asleep can miss some. Use Listening History has to be on in the Music settings of each device. Days before you turn it on show only each song's last play, so they're lower than what you really listened to.
- **Turn it off per app:** each Mac app has a "Show in HabitLens on iPhone" switch in its Settings.
- **Updates itself:** HabitLens for Mac checks for new versions as often as you choose (daily at first) and installs them automatically when your Mac isn't in use, asks first, or never checks. Check for Updates… is in the HabitLens menu.
- **Settings sync:** turn on "Sync settings with your other Macs" in Settings › General to keep the appearance, where HabitLens shows (Dock, menu bar, both or neither), asking before quitting, the update choices, the seconds saved per action, pages or websites for each browser and which meeting apps count the same on every Mac.
- **Keeps counting:** choose to count only while HabitLens is open, open it hidden at login, or run a background agent that counts even after you quit it. Only one can be on, so nothing is counted twice.
- **The usual Mac touches:** System, Light or Dark appearance, ask before quitting, in-app Help (⌘?), and an About window with the last 10 releases' notes.

## How it works

Each Mac app writes one CloudKit record per app per Mac to your private database in the `iCloud.com.smanke.HabitLens` container (zone `Habits`, record type `DailyCounts`). The record holds up to 400 days of counts. It is written at most once a minute, and only when a count changes. HabitLens on iPhone and Mac reads these records, adds them up, and hands the result to its widgets through an App Group.

The code a Mac app needs to send its counts is in [`MacPublisher/`](MacPublisher). Apps that can't send their own are measured by HabitLens for Mac (`Mac/MeasuredApps.swift`, `Mac/FrontTimeTracker.swift`), which reads only the files you pick and recounts every 15 minutes while it's open.

**Updates:** HabitLens for Mac reads the latest release of `smanke-org/HabitLens` from GitHub, downloads `HabitLens.dmg`, and installs it only if it is signed with the same Developer ID and notarized. An automatic install waits until HabitLens isn't counting, no app is presenting, and the Mac has been idle for 2 minutes. To replace itself in Applications the Mac app isn't sandboxed (1.0.0 was; its settings are brought over on first launch, and 1.0.0 itself has to be updated by downloading the new version once). The widget stays sandboxed.

**Settings sync:** with sync on, the synced settings go to a `settings_mac` record in your private CloudKit `Habits` zone (encrypted), last change wins. The files each Mac reads, the apps it times, and every count stay on that Mac. Chart cards sync separately, as one `settings_charts` record in the `Habits` zone (encrypted), newest change wins.

## Build

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open HabitLens.xcodeproj
```

- **HabitLens** is the iPhone app and widget. Debug builds read CloudKit's Development database; Release builds read Production.
- **HabitLensMac** is the Mac app and its desktop widget. For a build outside Xcode, archive it and export it for Developer ID, which signs it for CloudKit's Production database.
- To build under your own Apple developer account, change the team, bundle IDs, iCloud container and App Group in `project.yml` and the entitlements files.
- `Tools/make_icns.sh` redraws the icons.

## License

© 2026 Steve Manke. All rights reserved.
