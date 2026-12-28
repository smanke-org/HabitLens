# HabitLens for Mac: App Store Connect listing (draft)

App Store Connect record: https://appstoreconnect.apple.com/apps/6850028311 (Apple ID 6850028311), created 2026-12-20, version 1.1.6 (build 19) submitted 2026-12-27 in place of 1.1.1.

The app record is separate from the iPhone app's: the bundle ID stays `com.smanke.HabitLensMac`. The price is free.

## App information

- **Name:** HabitLens for Mac. App names are unique across the store, and "HabitLens: Habit Heat Map" is the iPhone app's.
- **Subtitle (30 max):** Your app habits, one heat map
- **Category:** Productivity. Secondary: Utilities.
- **Bundle ID:** com.smanke.HabitLensMac
- **SKU:** habitlens-mac
- **Content rights:** no third-party content
- **Age rating:** 4+ (none of the content questions apply)
- **Copyright:** © 2026 Steve Manke
- **Support URL:** https://stevemanke.com/habitlens/
- **Privacy policy URL:** https://stevemanke.com/habitlens-privacy-policy/

## Promotional text (170 max)

See which apps you really use, day by day. HabitLens gathers your counts from every Mac and iPhone into one heat map, with desktop widgets and charts.

## Description

HabitLens shows your work in your apps, day by day, as a heat map. Each square is a day, and the brighter it is, the more you did.

It brings together:
- The Activity reports your other apps already keep.
- Apps it measures itself: Scrivener, Chrome, Cotypist and FluidVoice from the files you pick, Zoom and Teams meetings, and your Apple Music listening.
- Your steps, photos, reminders and calendar from HabitLens on iPhone.

You see it all in one window and one widget, from every Mac and iPhone you use.

FEATURES
- Heat-map widgets for the desktop in small, medium and large sizes.
- The Habit Chart widget puts any chart on your desktop.
- One app or all of them, one device or all of them, added up.
- Charts you choose: where your days go, how your mix changed, this year vs last year, your week per app, streaks, what goes together and more.
- Apple Music: minutes listened, songs played and different artists each day.
- Meetings: minutes Zoom or Teams has your microphone open. HabitLens never listens.
- Time any other app as minutes in front, always shown with a clock, never as work done.
- Keeps counting in the background, even after you quit, if you choose.
- Your charts and settings follow you to your other Macs and your iPhone.

PRIVATE BY DESIGN
Only the number per day goes to your own iCloud, in encrypted fields. What you wrote, listened to or browsed never leaves your Mac. There are no accounts, ads or tracking.

## Keywords (100 max)

habit,tracker,heat map,streak,widget,productivity,screen time,activity,stats,music,writing,focus

## What's New (first version)

First Mac App Store release.

## Screenshots (2880×1800, no alpha): docs/appstore-mac/

1. 1-heatmap.png: "Every app you use, in one heat map"
2. 2-charts.png: "Charts that show how your habits change"
3. 3-light.png: "From every Mac and iPhone you use"

## App Privacy

**Data Not Collected.** This matches the iPhone app. The counts go to the user's own private CloudKit database, which the developer can't read.

## App Review notes

HabitLens shows daily counts as a heat map. It needs nothing to get started: until a device sends counts, it shows sample data, labeled "Sample data" in the toolbar.

Where the counts come from:
- **Other apps by the same developer** write one encrypted record per day to the user's private CloudKit database. HabitLens only reads them.
- **Settings › Apps** counts these on the Mac:
  - Words written, from files the user picks in an Open panel (Scrivener, Chrome, Cotypist, FluidVoice).
  - Apple Music, after the Media & Apple Music permission: play counts in the Mac's library through the iTunesLibrary framework, and the account's recently played songs through MusicKit. Song names stay on the Mac.
  - Meeting minutes. HabitLens reads the CoreAudio property that says whether Zoom or Teams has audio input running. It never records or listens.
  - The minutes an app the user adds is the app in front, from NSWorkspace.
- **The optional background agent** (Settings › General › Counting) is a launch agent registered with SMAppService. It runs only when the user picks it and stops when they choose another option.

Nothing leaves the device except the daily totals, which go to the user's own iCloud.
