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

HabitLens for Mac also measures apps that can't send their own counts. Turn them on in its Settings:

| App | What a day counts |
|---|---|
| Scrivener | words written, from each project's writing history |
| Chrome, Safari | pages visited, or different websites |
| Messages | messages you send |
| Cotypist | words it completes |
| FluidVoice | words you dictate |
| Zoom, Microsoft Teams | minutes in meetings (while the app has the microphone open) |
| Any other app | minutes in front, the only thing HabitLens can see of it |

**Why:** each app already keeps its own Activity report, but you only see it when you open that app. HabitLens puts all of them on your Home Screen and desktop, so you can see at a glance which tools you really use and how your habits change over weeks and months.

## Download

### [⬇ Download HabitLens for Mac](https://github.com/smanke-org/HabitLens/releases/latest/download/HabitLens.dmg)

1. Open `HabitLens.dmg` and drag HabitLens onto Applications.
2. Open HabitLens. It needs macOS 14 or later and your iCloud account.
3. To add the widget, Control-click the desktop, choose Edit Widgets, and search for HabitLens.

The iPhone app isn't in the App Store yet; build it from source (see below).

HabitLens shows counts from these apps, as of these versions: TextLens 1.2.7, PasteLens 1.3.4, SnagAnything 1.4.0, ToolHUD 2.2.3, AIAutoComplete 1.2.0 and JumpFolder 1.0.9.

## Features

<p><img src="docs/images/app.jpg" width="300" alt="HabitLens on iPhone: streak, a year of days as a heat map, and the weekly rhythm"> <img src="docs/images/home-widget.jpg" width="300" alt="The HabitLens widget on the iPhone Home Screen"></p>

<sub>Shown with sample data.</sub>

- **Heat-map widgets** for the iPhone Home Screen and the Mac desktop in small, medium and large sizes, plus iPhone Lock Screen widgets.
- **One app or all of them, one Mac or all of them:** choose an app and a Mac in the widget or the app, or see everything added up.
- **Private by design:** only the numbers per day and each Mac's name go to your own iCloud, in encrypted fields. What you pasted, captured, typed, browsed, wrote or said never leaves the Mac.
- **Count more apps:** Add Apps… in HabitLens for Mac reads Scrivener, Chrome, Safari, Messages, Cotypist and FluidVoice from their own files (with history), counts Zoom and Teams meetings, and times any other app you pick. Timed apps always show "min in front" with a clock, so time is never mistaken for work done.
- **Turn it off per app:** each Mac app has a "Show in HabitLens on iPhone" switch in its Settings.

## How it works

Each Mac app writes one CloudKit record per app per Mac to your private database in the `iCloud.com.smanke.HabitLens` container (zone `Habits`, record type `DailyCounts`). The record holds up to 400 days of counts. It is written at most once a minute, and only when a count changes. HabitLens on iPhone and Mac reads these records, adds them up, and hands the result to its widgets through an App Group.

The code a Mac app needs to send its counts is in [`MacPublisher/`](MacPublisher). Apps that can't send their own are measured by HabitLens for Mac (`Mac/MeasuredApps.swift`, `Mac/FrontTimeTracker.swift`), which reads only the files you pick and recounts every 15 minutes while it's open.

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
