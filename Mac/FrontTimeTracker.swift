import AppKit
import CoreAudio
import CoreGraphics
import CryptoKit
import Foundation

/// Any app the person picks, counted as minutes it's the app in front. That's all HabitLens
/// can see of an app that keeps no stats of its own, so these always show as "min in front".
///
/// Every 15 seconds while HabitLens runs: if a picked app is in front and the person has
/// touched the keyboard or mouse in the last two minutes, it gets 15 seconds. Time away
/// (idle, asleep, locked) isn't counted. Counting starts the day an app is picked.
@Observable
@MainActor
final class FrontTimeTracker {
    static let shared = FrontTimeTracker()

    struct Tracked: Codable, Hashable, Identifiable {
        var bundleID: String
        var name: String
        var id: String { bundleID }
        var key: HabitApp { HabitApp(rawValue: FrontTimeTracker.key(for: bundleID)) }
    }

    private(set) var apps: [Tracked] = []
    /// bundle ID → "yyyy-MM-dd" → seconds in front.
    private(set) var seconds: [String: [String: Double]] = [:]
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var sinceSave: Double = 0
    static let tick: Double = 15
    static let idleLimit: Double = {
        #if DEBUG
        // Tests run while nobody is at the Mac: HABITLENS_IDLE_LIMIT stretches the limit.
        if let v = ProcessInfo.processInfo.environment["HABITLENS_IDLE_LIMIT"].flatMap(Double.init) { return v }
        #endif
        return 120
    }()

    private init() {
        if let data = defaults.data(forKey: "frontTime.apps"), let list = try? JSONDecoder().decode([Tracked].self, from: data) { apps = list }
        seconds = defaults.dictionary(forKey: "frontTime.seconds") as? [String: [String: Double]] ?? [:]
        meetingSeconds = defaults.dictionary(forKey: "meeting.seconds") as? [String: [String: Double]] ?? [:]
        for app in apps { TimeInFront.register(app.key.rawValue, name: app.name) }
    }

    nonisolated static func key(for bundleID: String) -> String {
        let digest = SHA256.hash(data: Data("HabitLens.front:\(bundleID)".utf8))
        return TimeInFront.prefix + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    func minutesToday(_ app: Tracked) -> Int { Int((seconds[app.bundleID]?[DayKey.key(.now)] ?? 0) / 60) }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { _ in
            Task { @MainActor in FrontTimeTracker.shared.sample() }
        }
        Task { await publishAll() }
    }

    // MARK: Meetings (Zoom, Teams)

    /// Bundle ID prefixes of each meeting app's processes (the app and its helpers).
    static let meetingPrefixes: [HabitApp: [String]] = [
        .zoom: ["us.zoom."],
        .teams: ["com.microsoft.teams"],
    ]

    func meetingOn(_ app: HabitApp) -> Bool { defaults.bool(forKey: Self.meetingKey(app)) }

    private static func meetingKey(_ app: HabitApp) -> String { "meeting.\(app.rawValue)" }

    /// Which meeting apps are counted: synced between Macs (`SettingsSync`). The timed apps
    /// and every minute counted stay on this Mac.
    static var syncedKeys: [String] { HabitApp.known.filter(\.isMeeting).map(meetingKey) }

    /// Settings sync wrote another Mac's choices: a meeting app turned off there stops here
    /// and removes this Mac's record, as if it had been turned off here.
    func reloadSyncedChoices() {
        for app in HabitApp.known where app.isMeeting && !meetingOn(app) && meetingSeconds[app.rawValue] != nil {
            setMeeting(app, on: false)
        }
    }

    func setMeeting(_ app: HabitApp, on: Bool) {
        defaults.set(on, forKey: Self.meetingKey(app))
        if !on {
            reloadFromDefaults()
            meetingSeconds[app.rawValue] = nil
            save()
            MeasuredApps.shared.deleteRecord(app)
        }
    }

    func meetingMinutesToday(_ app: HabitApp) -> Int { Int((meetingSeconds[app.rawValue]?[DayKey.key(.now)] ?? 0) / 60) }

    /// app key → "yyyy-MM-dd" → seconds with the microphone open.
    private(set) var meetingSeconds: [String: [String: Double]] = [:]

    /// The bundle IDs of processes using audio input right now (CoreAudio's process list).
    nonisolated static func processesUsingMicrophone() -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [String] = []
        for id in ids {
            var running: UInt32 = 0
            var rsize = UInt32(MemoryLayout<UInt32>.size)
            var raddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &raddr, 0, nil, &rsize, &running) == noErr, running != 0 else { continue }
            var bundle: Unmanaged<CFString>?
            var bsize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var baddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(id, &baddr, 0, nil, &bsize, &bundle) == noErr, let b = bundle?.takeRetainedValue() {
                out.append(b as String)
            }
        }
        return out
    }

    /// Every 15 seconds: adds the tick to the app in front and to meetings in progress, and
    /// saves at once. The window app and the agent share these numbers, so each tick reads
    /// what's saved, adds to it and writes it back; nothing is held unsaved in memory.
    private func sample() {
        reloadFromDefaults()
        guard CountingMode.shared.countsHere else { return }
        var changed = false
        let today = DayKey.key(.now)
        let on = HabitApp.known.filter { $0.isMeeting && meetingOn($0) }
        if !on.isEmpty {
            let live = Self.processesUsingMicrophone()
            for app in on where live.contains(where: { id in (Self.meetingPrefixes[app] ?? []).contains { id.hasPrefix($0) } }) {
                meetingSeconds[app.rawValue, default: [:]][today, default: 0] += Self.tick
                changed = true
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           apps.contains(where: { $0.bundleID == front }),
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < Self.idleLimit {
            seconds[front, default: [:]][today, default: 0] += Self.tick
            changed = true
        }
        guard changed else { return }
        save()
        sinceSave += Self.tick
        if sinceSave >= 60 {
            sinceSave = 0
            Task { await publishAll() }   // MeasuredApps skips it if the minutes didn't change
        }
    }

    private func save() {
        defaults.set(seconds, forKey: "frontTime.seconds")
        defaults.set(meetingSeconds, forKey: "meeting.seconds")
    }

    /// The app list is changed only in the window app (Settings › Apps); the counts by
    /// whichever process counts. Both are read back before each sample.
    private func saveApps() {
        defaults.set(try? JSONEncoder().encode(apps), forKey: "frontTime.apps")
    }

    private func reloadFromDefaults() {
        if let data = defaults.data(forKey: "frontTime.apps"), let list = try? JSONDecoder().decode([Tracked].self, from: data) { apps = list }
        seconds = defaults.dictionary(forKey: "frontTime.seconds") as? [String: [String: Double]] ?? seconds
        meetingSeconds = defaults.dictionary(forKey: "meeting.seconds") as? [String: [String: Double]] ?? meetingSeconds
    }

    private func publishAll() async {
        for app in HabitApp.known where app.isMeeting && meetingOn(app) {
            let days = (meetingSeconds[app.rawValue] ?? [:]).mapValues { Int($0 / 60) }.filter { $0.value > 0 }
            await MeasuredApps.shared.publish(app, days: days)
        }
        for app in apps {
            let days = (seconds[app.bundleID] ?? [:]).mapValues { Int($0 / 60) }.filter { $0.value > 0 }
            await MeasuredApps.shared.publish(app.key, days: days, appName: app.name)
        }
    }

    /// Asks for an app in /Applications and starts timing it.
    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose apps to time. HabitLens can only count the minutes each one is in front, not what you do in it."
        panel.prompt = "Track"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, !apps.contains(where: { $0.bundleID == id }) else { continue }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            let app = Tracked(bundleID: id, name: name)
            apps.append(app)
            TimeInFront.register(app.key.rawValue, name: name)
        }
        apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        saveApps()
    }

    func remove(_ app: Tracked) {
        reloadFromDefaults()
        apps.removeAll { $0 == app }
        seconds[app.bundleID] = nil
        saveApps()
        save()
        MeasuredApps.shared.deleteRecord(app.key)
    }

    func icon(_ app: Tracked) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}
