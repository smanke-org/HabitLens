import Foundation

/// Where the app leaves the latest snapshot for the widget, and the settings both share.
enum HabitStore {
    #if os(macOS)
    /// macOS app groups outside the App Store are prefixed with the team ID.
    static let appGroup = "32CWL275JJ.com.smanke.HabitLens"
    #else
    static let appGroup = "group.com.smanke.HabitLens"
    #endif

    /// The App Group's defaults, or standard defaults where the group isn't provisioned
    /// (the widget then falls back to sample data on its own).
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    private static var snapshotURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "snapshot.json")
    }

    static func load() -> HabitSnapshot {
        // Screenshots for the website and README: `--sample` shows the sample data.
        if CommandLine.arguments.contains("--sample") { return SampleData.snapshot() }
        if let url = snapshotURL, let data = try? Data(contentsOf: url),
           let snap = try? JSONDecoder.habit.decode(HabitSnapshot.self, from: data) {
            TimeInFront.register(snap.devices)
            return snap
        }
        return SampleData.snapshot()
    }

    static func save(_ snapshot: HabitSnapshot) {
        guard let url = snapshotURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.habit.encode(snapshot).write(to: url, options: .atomic)
        } catch {
            NSLog("HabitLens: couldn't save snapshot: \(error.localizedDescription)")
        }
    }

    // MARK: - Counts that stay on this device

    private static let localKey = "local.devices"

    /// Counts kept on this device only (Health steps), added to every snapshot it shows.
    static func localDevices() -> [DeviceCounts] {
        guard let data = defaults.data(forKey: localKey) else { return [] }
        return (try? JSONDecoder.habit.decode([DeviceCounts].self, from: data)) ?? []
    }

    static func saveLocal(_ counts: DeviceCounts) {
        var all = localDevices().filter { $0.app != counts.app }
        all.append(counts)
        defaults.set(try? JSONEncoder.habit.encode(all), forKey: localKey)
    }

    static func removeLocal(_ app: HabitApp) {
        let all = localDevices().filter { $0.app != app }
        defaults.set(try? JSONEncoder.habit.encode(all), forKey: localKey)
    }

    static func clear() {
        if let url = snapshotURL { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: - Time-saved factors

    static func factors() -> [HabitApp: Double] {
        var out: [HabitApp: Double] = [:]
        for app in HabitApp.allCases {
            let v = defaults.double(forKey: factorKey(app))
            out[app] = v > 0 ? v : app.defaultSecondsSaved
        }
        return out
    }

    static func setFactor(_ seconds: Double, for app: HabitApp) {
        defaults.set(seconds, forKey: factorKey(app))
    }

    /// Where an app's seconds-saved factor is kept (synced between Macs by HabitLens for Mac).
    static func factorKey(_ app: HabitApp) -> String { "secondsSaved.\(app.rawValue)" }
}

extension JSONEncoder {
    static let habit: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}

extension JSONDecoder {
    static let habit: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

/// Believable made-up counts for two Macs, the same every time for a given day, so the
/// widget and screenshots look real before any Mac publishes.
enum SampleData {
    static let macs = [("sample-studio", "Mac Studio"), ("sample-air", "MacBook Air")]

    /// The App Store build can't count Safari, Messages or Audible, so its sample (and its
    /// screenshots) leave them out.
    static func shows(_ app: HabitApp) -> Bool {
        #if APPSTORE
        return ![.safari, .safariSites, .messages, .audible, .audibleBooks].contains(app)
        #else
        return true
        #endif
    }

    static func snapshot(today: Date = .now, calendar: Calendar = .current) -> HabitSnapshot {
        let start = calendar.startOfDay(for: today)
        var devices: [DeviceCounts] = []
        for (m, mac) in macs.enumerated() {
            for (a, app) in HabitApp.known.enumerated() where SampleData.shows(app) {
                var days: [String: Int] = [:]
                for i in 0..<400 {
                    let date = calendar.date(byAdding: .day, value: -i, to: start)!
                    let n = count(app: app, macIndex: m, appIndex: a, date: date, calendar: calendar)
                    if n > 0 { days[DayKey.key(date)] = n }
                }
                devices.append(DeviceCounts(app: app, deviceID: mac.0, deviceName: mac.1, updated: today, days: days))
            }
        }
        return HabitSnapshot(devices: devices, fetched: today, isSample: true)
    }

    private static func count(app: HabitApp, macIndex: Int, appIndex: Int, date: Date, calendar: Calendar) -> Int {
        let dayNumber = Int(date.timeIntervalSinceReferenceDate / 86_400)
        var rng = SplitMix(seed: UInt64(bitPattern: Int64(dayNumber &* 31 &+ appIndex &* 7919 &+ macIndex &* 104_729)))
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        let weekend = weekday == 1 || weekday == 7
        // The laptop is used less, and mostly at weekends.
        let macFactor = macIndex == 0 ? (weekend ? 0.25 : 1.0) : (weekend ? 0.6 : 0.3)
        // A quiet stretch now and then (holidays), and the odd day off.
        if dayNumber % 97 < 6 || rng.next() < 0.08 { return 0 }
        let base: Double = switch app {
        case .pasteLens: 38
        case .snagAnything: 9
        case .textLens: 5
        case .toolHUD: 22
        case .aiAutoComplete: 420
        case .jumpFolder: 14
        case .m3Distance: 6000
        case .m3Clicks: 1800
        case .m3Keystrokes: 9000
        case .scrivener: 900
        case .chrome: 120
        case .safari: 60
        case .messages: 25
        case .cotypist: 300
        case .fluidVoice: 250
        case .zoom: 40
        case .teams: 60
        case .audible: 45
        case .audibleBooks: 0
        case .musicMinutes: 60
        case .musicSongs: 18
        case .musicArtists: 7
        case .steps: 7000
        case .calendar: 4
        case .photos: 6
        case .reminders: 3
        case .chromeSites: 0   // a browser shows pages or websites, so the sample shows pages
        case .safariSites: 0
        default: 0
        }
        // Apps "arrive" at different times, so the year shows growth.
        let age = Int(Date.now.timeIntervalSinceReferenceDate / 86_400) - dayNumber
        // By position in HabitApp.known; an app past the end has been there all year.
        let arrivals = [400, 380, 260, 330, 150, 60, 400, 400, 400, 400, 400, 400, 400, 400, 400, 200, 120, 300, 300, 400, 400, 400, 400, 400, 400]
        let arrival = appIndex < arrivals.count ? arrivals[appIndex] : 400
        if age > arrival { return 0 }
        let n = base * macFactor * (0.35 + 1.3 * rng.next())
        return Int(n.rounded())
    }
}

/// Tiny deterministic random numbers for the sample data.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}
