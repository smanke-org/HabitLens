#!/bin/bash
# Builds the GitHub release of the Mac HabitLens (app + desktop widget) into
# .build/app/HabitLens.app, ready for ./notarize.sh and ./make_dmg.sh.
#
# HabitLens reads CloudKit, which needs a provisioning profile in the app. So this archives
# the HabitLensMac scheme and exports it for Developer ID with automatic signing; the export
# points the app at CloudKit's Production database.
set -euo pipefail
cd "$(dirname "$0")"

xcodegen generate >/dev/null
rm -rf .build/xcode-release .build/app .build/HabitLens.xcarchive .build/export
xcodebuild -project HabitLens.xcodeproj -scheme HabitLensMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath .build/HabitLens.xcarchive \
  -derivedDataPath .build/xcode-release -allowProvisioningUpdates archive | grep -E "error:|ARCHIVE" || true
[ -d .build/HabitLens.xcarchive ] || { echo "Archive failed." >&2; exit 1; }

cat > .build/export-options.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>32CWL275JJ</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath .build/HabitLens.xcarchive -exportPath .build/export \
  -exportOptionsPlist .build/export-options.plist -allowProvisioningUpdates | grep -E "error:|EXPORT" || true

APP=".build/export/HabitLens.app"
[ -d "$APP" ] || { echo "Export failed." >&2; exit 1; }
[ -d "$APP/Contents/PlugIns/HabitLensMacWidget.appex" ] || { echo "The widget is missing." >&2; exit 1; }
ENTITLEMENTS=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null || true)
case "$ENTITLEMENTS" in
  *get-task-allow*) echo "The app carries get-task-allow; notarization would reject it." >&2; exit 1 ;;
esac
[ -f "$APP/Contents/embedded.provisionprofile" ] || { echo "No provisioning profile in the app; CloudKit won't work." >&2; exit 1; }
# (plutil can't be used here: it reads the dots in the key as a path.)
case "$ENTITLEMENTS" in
  *"<key>com.apple.developer.icloud-container-environment</key><string>Production</string>"*) ;;
  *) echo "The app isn't set to CloudKit's Production environment." >&2; exit 1 ;;
esac

mkdir -p .build/app
ditto "$APP" .build/app/HabitLens.app
codesign --verify --deep --strict .build/app/HabitLens.app
codesign -dvv .build/app/HabitLens.app 2>&1 | grep -E "^Authority=Developer ID|^Timestamp="
echo "Built .build/app/HabitLens.app ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' .build/app/HabitLens.app/Contents/Info.plist))"

# Build copies register with Launch Services, and each one's widget then shows up again in
# the widget gallery next to the installed app's. Keep only /Applications registered.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for copy in "$PWD/.build/app/HabitLens.app" "$APP" "$PWD/.build/dd/Build/Products/Debug/HabitLens.app"; do
  [ -d "$copy" ] && "$LSREGISTER" -u "$copy" 2>/dev/null || true
done
