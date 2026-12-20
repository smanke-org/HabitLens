import AppKit

/// HabitLens started by launchd with `--agent` (see CountingMode): no window, Dock icon or
/// menus. It counts the timed apps and meetings, reads the measured apps' files and Audible,
/// and sends the counts, just as the window app does. Settings changed in the window reach
/// it through the shared preferences, which it reads again before each count.
@MainActor
enum Agent {
    static let isAgent = CommandLine.arguments.contains("--agent")

    /// Whether a process's arguments include --agent (sysctl KERN_PROCARGS2).
    nonisolated static func isAgentProcess(_ pid: pid_t) -> Bool {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return false }
        return String(decoding: buffer.prefix(size).map { $0 == 0 ? 10 : $0 }, as: UTF8.self)
            .split(separator: "\n").contains("--agent")
    }

    private static var timer: Timer?
    private static let launchedVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String

    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Diagnostics.note("agent \(AppInfo.displayVersion) started from \(Bundle.main.bundlePath)")
        MeasuredApps.shared.start()
        FrontTimeTracker.shared.start()
        AudibleSource.shared.start()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in check() }
        }
        app.run()
    }

    /// Picks up settings from the window app, and quits after an update so launchd starts
    /// the new version (KeepAlive).
    private static func check() {
        let onDisk = NSDictionary(contentsOf: Bundle.main.bundleURL.appending(path: "Contents/Info.plist"))?["CFBundleVersion"] as? String
        if let onDisk, onDisk != launchedVersion {
            Diagnostics.note("agent: HabitLens was updated to \(onDisk); restarting")
            exit(0)
        }
        UserDefaults.standard.synchronize()
        MeasuredApps.shared.reloadLocations()
        MeasuredApps.shared.reloadSyncedChoices()
    }
}
