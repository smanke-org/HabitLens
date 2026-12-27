import AppKit

// `HabitLens --dump` prints every published record read from iCloud as JSON and quits.
if CommandLine.arguments.contains("--dump") {
    Task.detached {
        FileHandle.standardError.write(Data("fetching from \(HabitRecord.containerID)…\n".utf8))
        do {
            let devices = try await HabitCloud.shared.fetchAll()
            let data = try JSONEncoder.habit.encode(devices.sorted { $0.app.rawValue < $1.app.rawValue })
            print(String(decoding: data, as: UTF8.self))
            exit(0)
        } catch {
            print("error: \(error)")
            exit(1)
        }
    }
    dispatchMain()
}

// `HabitLens --sandbox-check` tries each thing the sandboxed App Store build depends on and
// prints what worked. Run the binary itself from Terminal so the sandbox applies.
if CommandLine.arguments.contains("--sandbox-check") {
    Task.detached { await SandboxCheck.run(); exit(0) }
    dispatchMain()
}

// `HabitLens --music-check` prints the Apple Music account's recently played songs and quits.
if CommandLine.arguments.contains("--music-check") {
    Task.detached {
        if CommandLine.arguments.contains("--raw") { await RecentlyPlayed.printRaw(); exit(0) }
        do {
            let plays = try await RecentlyPlayed.fetch()
            print("\(plays.count) recently played songs, newest first")
            for (i, p) in plays.enumerated() { print(i + 1, p.id, "\(p.seconds)s", p.artist, "-", p.title) }
            exit(0)
        } catch {
            print("error: \(error.localizedDescription) (\(error))")
            exit(1)
        }
    }
    dispatchMain()
}

// `HabitLens --music-try <AppleMusic.json>` counts from a copy of the log and prints the last
// days. Updates only that copy; publishes nothing.
if let i = CommandLine.arguments.firstIndex(of: "--music-try"), CommandLine.arguments.count > i + 1 {
    let file = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    Task.detached {
        do {
            let asked = Date.now
            let plays = try await RecentlyPlayed.fetch()
            let log = try MusicLog.tryOut(file, recent: plays, asked: asked)
            for day in log.songs.keys.sorted().suffix(12) {
                print(day, log.songs[day] ?? 0, "songs", (log.seconds[day] ?? 0) / 60, "min", log.artists[day]?.count ?? 0, "artists")
            }
            exit(0)
        } catch { print("error: \(error)"); exit(1) }
    }
    dispatchMain()
}

// `HabitLens --agent`: the background agent launchd starts (Mac/Agent.swift).
if CommandLine.arguments.contains("--agent") {
    MainActor.assumeIsolated { Agent.run() }
}

// Everything else (including `--snapshot`, see Snapshot.swift) starts in AppDelegate.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
