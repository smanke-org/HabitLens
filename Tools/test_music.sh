#!/bin/bash
# Tests Apple Music counting (Mac/MusicLog.swift, Mac/RecentlyPlayed.swift).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)/test_music"
swiftc -swift-version 5 Tools/tests/main.swift Mac/MusicLog.swift Mac/RecentlyPlayed.swift "$(grep -l 'enum DayKey' Shared/*.swift)" $(ls Shared/HabitModel.swift Shared/HabitStore.swift | grep -v "$(grep -l 'enum DayKey' Shared/*.swift)") -o "$OUT"
"$OUT"
