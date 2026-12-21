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
        started = Date()
        // macOS still sees the agent as HabitLens being open, so opening HabitLens from
        // Finder, the Dock or Spotlight only reaches this process (1.0.3 showed nothing).
        // Pass those on to a new window app. The handlers go in once the app has finished
        // launching: NSApplication puts in its own then, replacing any set before.
        // finishLaunching also makes an app without LSUIElement a regular one again, which put
        // the agent in the app switcher and in ToolHUD's menu as a second HabitLens. Hide it again.
        DispatchQueue.main.async {
            installOpenHandlers()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { hide() }
        }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in MainActor.assumeIsolated { hide() } }
        Diagnostics.note("agent \(AppInfo.displayVersion) started from \(Bundle.main.bundlePath)")
        MeasuredApps.shared.start()
        FrontTimeTracker.shared.start()
        #if !APPSTORE
        AudibleSource.shared.start()
        #endif
        AppleMusicSource.shared.start()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in check() }
        }
        app.run()
    }

    /// Out of the Dock and the app switcher. A regular app can become accessory but not
    /// prohibited, so fall back to accessory.
    private static func hide() {
        let before = NSApp.activationPolicy().rawValue
        if !NSApp.setActivationPolicy(.prohibited) { NSApp.setActivationPolicy(.accessory) }
        Diagnostics.note("agent: activation policy \(before) -> \(NSApp.activationPolicy().rawValue)")
    }

    nonisolated(unsafe) private static var started = Date.distantPast
    private static let opener = Opener()

    private static func installOpenHandlers() {
        let events = NSAppleEventManager.shared()
        let core = AEEventClass(kCoreEventClass)
        for id in [kAEOpenApplication, kAEReopenApplication, kAEOpenDocuments] {
            events.setEventHandler(opener, andSelector: #selector(Opener.open(_:reply:)), forEventClass: core, andEventID: AEEventID(id))
        }
        events.setEventHandler(opener, andSelector: #selector(Opener.open(_:reply:)),
                               forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    final class Opener: NSObject {
        @MainActor @objc func open(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
            // An open event as launchd starts the agent at login isn't someone opening
            // HabitLens: ignore it, so login doesn't open a window.
            if event.eventID == AEEventID(kAEOpenApplication), Date().timeIntervalSince(Agent.started) < 10 { return }
            let me = ProcessInfo.processInfo.processIdentifier
            if let window = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
                .first(where: { $0.processIdentifier != me && !$0.isTerminated && !Agent.isAgentProcess($0.processIdentifier) }) {
                window.activate()
                return
            }
            Diagnostics.note("agent: passing an open request to a new HabitLens window app")
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
                if let error { Diagnostics.note("agent: couldn't open the window app: \(error.localizedDescription)") }
            }
        }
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
