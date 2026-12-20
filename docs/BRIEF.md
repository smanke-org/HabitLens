# HabitLens — brief

One heatmap of how much you use your own tools, on the iPhone Home and Lock Screen first, then on the Mac.

## What it shows
- A year-style heatmap combining Activity from PasteLens, SnagAnything, TextLens, ToolHUD and AIAutoComplete.
- Each day's cell is tinted by the app used most that day; brightness = total.
- Streak (current + best), today vs. daily average, weekly rhythm strip.
- Estimated time saved (per-app minutes-per-action factors, editable in the app).
- Widget options: all apps or one app; All devices or one device.
- Lock Screen: ring of today vs. average. Tap a day → the companion app's breakdown for that day.

## Data path (CloudKit)
The apps' existing Activity sync can't be reused: each app has its own container and seals records with its own sync key, which the iPhone never has.

New shared container **iCloud.com.smanke.HabitLens**, private database, zone `Habits`.
- Record type `DailyCounts`, record name `<app>_<deviceID>` — one writer per record, as in ActivitySync, so no conflicts.
- Fields: `app` (String), `deviceID`, `deviceName`, `updated` (Date), and in `encryptedValues`: `days` (JSON `{"yyyy-MM-dd": count}`, last 400 days). Counts only, never content.
- Each Mac app adds the container to its entitlements and publishes after `ActivityStore.record`, debounced.
- The iOS app fetches on launch, on a silent CloudKit push (subscription), and in the widget timeline (refresh about hourly), then writes a snapshot into the App Group `group.com.smanke.HabitLens` for the widget.

## Phases
1. iOS app + widgets on sample data (this step).
2. CloudKit read path in the iOS app; publisher in one Mac app (TextLens) end to end.
3. Publisher in the other four apps (one release each).
4. macOS widget reading the same container.
