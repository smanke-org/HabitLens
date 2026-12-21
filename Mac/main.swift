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
