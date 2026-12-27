import Foundation
import SwiftUI

/// An app whose counts HabitLens combines: one of the known apps below, or any app the
/// person picked on a Mac, which HabitLens can only measure as time in front.
///
/// A struct with static members rather than an enum, so picked apps fit in beside the
/// known ones. Switches over the known apps need a `default:` for the picked ones.
struct HabitApp: RawRepresentable, Hashable, Codable, Identifiable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static let pasteLens = HabitApp(rawValue: "pasteLens")
    static let snagAnything = HabitApp(rawValue: "snagAnything")
    static let textLens = HabitApp(rawValue: "textLens")
    static let toolHUD = HabitApp(rawValue: "toolHUD")
    static let aiAutoComplete = HabitApp(rawValue: "aiAutoComplete")
    static let jumpFolder = HabitApp(rawValue: "jumpFolder")
    /// M3 Tracker: how far the pointer moved (feet), clicks and keystrokes per day.
    static let m3Distance = HabitApp(rawValue: "m3Distance")
    static let m3Clicks = HabitApp(rawValue: "m3Clicks")
    static let m3Keystrokes = HabitApp(rawValue: "m3Keystrokes")
    /// Apps that can't publish: HabitLens for Mac measures them itself from their own files.
    static let scrivener = HabitApp(rawValue: "scrivener")
    static let chrome = HabitApp(rawValue: "chrome")
    static let safari = HabitApp(rawValue: "safari")
    static let messages = HabitApp(rawValue: "messages")
    static let cotypist = HabitApp(rawValue: "cotypist")
    static let fluidVoice = HabitApp(rawValue: "fluidVoice")
    /// Meeting apps: minutes the app had the microphone open, measured by HabitLens for Mac.
    static let zoom = HabitApp(rawValue: "zoom")
    static let teams = HabitApp(rawValue: "teams")
    /// Counted on the iPhone itself.
    /// Audible, read by HabitLens for Mac from Audible's web service.
    static let audible = HabitApp(rawValue: "audible")
    static let audibleBooks = HabitApp(rawValue: "audibleBooks")
    /// Apple Music, read by HabitLens for Mac from the account's recently played songs and the Music library's play counts.
    static let musicMinutes = HabitApp(rawValue: "musicMinutes")
    static let musicSongs = HabitApp(rawValue: "musicSongs")
    static let musicArtists = HabitApp(rawValue: "musicArtists")
    static let steps = HabitApp(rawValue: "steps")
    static let calendar = HabitApp(rawValue: "calendar")
    static let photos = HabitApp(rawValue: "photos")
    static let reminders = HabitApp(rawValue: "reminders")
    /// Logged with "Log to HabitLens": "log_" plus a hash of the habit's name.
    static let loggedPrefix = "log_"
    /// A browser counted by different websites a day instead of pages (one or the other).
    static let chromeSites = HabitApp(rawValue: "chromeSites")
    static let safariSites = HabitApp(rawValue: "safariSites")

    static let known: [HabitApp] = [.pasteLens, .snagAnything, .textLens, .toolHUD, .aiAutoComplete, .jumpFolder, .m3Distance, .m3Clicks, .m3Keystrokes,
                                    .scrivener, .chrome, .chromeSites, .safari, .safariSites, .messages, .cotypist, .fluidVoice, .zoom, .teams, .audible, .audibleBooks, .musicMinutes, .musicSongs, .musicArtists, .steps, .calendar, .photos, .reminders]

    /// The known apps, then every picked app HabitLens has heard of, by name.
    static var allCases: [HabitApp] {
        known + TimeInFront.names().sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
            .map { HabitApp(rawValue: $0.key) }
    }

    var id: String { rawValue }

    /// Every app, sorted by name, for the App menus and the widget's choices.
    static var alphabetical: [HabitApp] {
        allCases.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A picked app, counted in minutes in front. Its key is "front_" plus a hash of its
    /// bundle ID, so the one field iCloud stores unencrypted never names the app.
    var isTimeInFront: Bool { rawValue.hasPrefix(TimeInFront.prefix) }

    /// A habit logged on the iPhone (Shortcuts action or the + button).
    var isLogged: Bool { rawValue.hasPrefix(HabitApp.loggedPrefix) }

    /// Counted on the iPhone (Health, Calendar, Photos, Reminders).
    var isPhone: Bool { [.steps, .calendar, .photos, .reminders].contains(self) }

    /// Health data, which Apple doesn't allow in iCloud (App Review Guideline 5.1.3): counted
    /// and shown on the iPhone only, never published.
    var staysOnDevice: Bool { self == .steps }

    /// Named by the person rather than built in: a timed app or a logged habit.
    var isNamed: Bool { isTimeInFront || isLogged }

    /// Measured by HabitLens for Mac from the app's own files.
    var isMeasured: Bool { [.scrivener, .chrome, .safari, .messages, .cotypist, .fluidVoice, .chromeSites, .safariSites].contains(self) }
    /// Whether this Mac's HabitLens can measure it. The App Store build is sandboxed, and the
    /// sandbox keeps Safari's history and Messages out even with Full Disk Access; counts
    /// from other Macs still show.
    var isMeasuredHere: Bool {
        #if APPSTORE
        return isMeasured && ![.safari, .messages, .safariSites].contains(self)
        #else
        return isMeasured
        #endif
    }

    /// Read from Audible's web service after the person signs in.
    var isAudible: Bool { self == .audible || self == .audibleBooks }

    /// Read from the account's recently played songs and the Music library's play counts.
    var isMusic: Bool { self == .musicMinutes || self == .musicSongs || self == .musicArtists }

    /// Counted as minutes in meetings (microphone in use), not from files.
    var isMeeting: Bool { self == .zoom || self == .teams }

    /// The websites count of a browser, set up through the browser's own row.
    var isSitesCount: Bool { self == .chromeSites || self == .safariSites }

    /// For a browser: its websites count; for a websites count: its browser.
    var sitesCounterpart: HabitApp? {
        switch self {
        case .chrome: .chromeSites
        case .safari: .safariSites
        case .chromeSites: .chrome
        case .safariSites: .safari
        default: nil
        }
    }

    /// Whether a count saves time (a paste does; a word written or a page visited doesn't).
    var savesTime: Bool { (!isMeasured && !isNamed && !isMeeting && !isPhone && !isAudible && !isMusic) || self == .cotypist || self == .fluidVoice }

    /// The apps whose counts feed "time saved".
    static var timeSavers: [HabitApp] { known.filter(\.savesTime) }

    var name: String {
        switch self {
        case .pasteLens: "PasteLens"
        case .snagAnything: "SnagAnything"
        case .textLens: "TextLens"
        case .toolHUD: "ToolHUD"
        case .aiAutoComplete: "AIAutoComplete"
        case .jumpFolder: "JumpFolder"
        case .m3Distance: "M3 mouse distance"
        case .m3Clicks: "M3 clicks"
        case .m3Keystrokes: "M3 keystrokes"
        case .scrivener: "Scrivener"
        case .chrome: "Chrome"
        case .safari: "Safari"
        case .messages: "Messages"
        case .cotypist: "Cotypist"
        case .fluidVoice: "FluidVoice"
        case .zoom: "Zoom"
        case .teams: "Microsoft Teams"
        case .audible: "Audible"
        case .audibleBooks: "Audible books"
        case .musicMinutes: "Apple Music"
        case .musicSongs: "Apple Music songs"
        case .musicArtists: "Apple Music artists"
        case .steps: "Steps"
        case .calendar: "Calendar"
        case .photos: "Photos"
        case .reminders: "Reminders"
        case .chromeSites: "Chrome websites"
        case .safariSites: "Safari websites"
        default: TimeInFront.names()[rawValue] ?? "App"
        }
    }

    /// What one count means, plural. Picked apps say "min in front" everywhere a count
    /// shows, so nobody mistakes time for work done.
    var unit: String {
        switch self {
        case .pasteLens: "pastes"
        case .snagAnything: "captures"
        case .textLens: "scans"
        case .toolHUD: "launches"
        case .aiAutoComplete: "words"
        case .jumpFolder: "jumps"
        case .m3Distance: "feet moved"
        case .m3Clicks: "clicks"
        case .m3Keystrokes: "keystrokes"
        case .scrivener: "words written"
        case .chrome, .safari: "pages"
        case .messages: "messages sent"
        case .cotypist: "words"
        case .fluidVoice: "words dictated"
        case .zoom, .teams: "min in meetings"
        case .audible: "min listened"
        case .audibleBooks: "books finished"
        case .musicMinutes: "min listened"
        case .musicSongs: "songs played"
        case .musicArtists: "artists"
        case .steps: "steps"
        case .calendar: "events"
        case .photos: "photos"
        case .reminders: "completed"
        case .chromeSites, .safariSites: "websites"
        default: isLogged ? "times" : "min in front"
        }
    }

    var symbol: String {
        switch self {
        case .pasteLens: "doc.on.clipboard"
        case .snagAnything: "camera.viewfinder"
        case .textLens: "text.viewfinder"
        case .toolHUD: "circle.hexagongrid"
        case .aiAutoComplete: "text.cursor"
        case .jumpFolder: "folder"
        case .m3Distance: "computermouse"
        case .m3Clicks: "cursorarrow.click"
        case .m3Keystrokes: "keyboard"
        case .scrivener: "book.pages"
        case .chrome: "globe"
        case .safari: "safari"
        case .messages: "message"
        case .cotypist: "text.append"
        case .fluidVoice: "waveform"
        case .zoom: "video"
        case .teams: "person.2.wave.2"
        case .audible: "headphones"
        case .audibleBooks: "books.vertical"
        case .musicMinutes: "music.note"
        case .musicSongs: "music.note.list"
        case .musicArtists: "music.mic"
        case .steps: "figure.walk"
        case .calendar: "calendar"
        case .photos: "photo"
        case .reminders: "checklist"
        case .chromeSites: "globe.americas"
        case .safariSites: "safari.fill"
        default: isLogged ? "plus.circle" : "clock"
        }
    }

    var color: Color {
        switch self {
        case .pasteLens: Color(red: 0.20, green: 0.62, blue: 0.96)
        case .snagAnything: Color(red: 0.96, green: 0.42, blue: 0.27)
        case .textLens: Color(red: 0.30, green: 0.78, blue: 0.47)
        case .toolHUD: Color(red: 0.66, green: 0.42, blue: 0.95)
        case .aiAutoComplete: Color(red: 0.98, green: 0.74, blue: 0.20)
        case .jumpFolder: Color(red: 0.40, green: 0.65, blue: 0.95)
        case .m3Distance: Color(red: 0.96, green: 0.50, blue: 0.13)
        case .m3Clicks: Color(red: 0.78, green: 0.36, blue: 0.10)
        case .m3Keystrokes: Color(red: 0.55, green: 0.45, blue: 0.85)
        case .scrivener: Color(red: 0.85, green: 0.30, blue: 0.45)
        case .chrome: Color(red: 0.26, green: 0.52, blue: 0.96)
        case .safari: Color(red: 0.18, green: 0.75, blue: 0.85)
        case .messages: Color(red: 0.20, green: 0.80, blue: 0.35)
        case .cotypist: Color(red: 0.95, green: 0.55, blue: 0.15)
        case .fluidVoice: Color(red: 0.55, green: 0.35, blue: 0.90)
        case .zoom: Color(red: 0.18, green: 0.45, blue: 0.98)
        case .teams: Color(red: 0.36, green: 0.36, blue: 0.75)
        case .audible: Color(red: 0.97, green: 0.60, blue: 0.10)
        case .audibleBooks: Color(red: 0.85, green: 0.45, blue: 0.05)
        case .musicMinutes: Color(red: 0.98, green: 0.24, blue: 0.35)
        case .musicSongs: Color(red: 0.86, green: 0.16, blue: 0.48)
        case .musicArtists: Color(red: 0.62, green: 0.20, blue: 0.70)
        case .steps: Color(red: 0.98, green: 0.32, blue: 0.40)
        case .calendar: Color(red: 0.95, green: 0.25, blue: 0.22)
        case .photos: Color(red: 0.98, green: 0.65, blue: 0.10)
        case .reminders: Color(red: 0.25, green: 0.55, blue: 0.98)
        case .chromeSites: Color(red: 0.16, green: 0.38, blue: 0.80)
        case .safariSites: Color(red: 0.10, green: 0.58, blue: 0.70)
        default: Color(hue: hashHue, saturation: 0.55, brightness: 0.85)
        }
    }

    /// A steady hue per picked app, from its key.
    private var hashHue: Double {
        Double(rawValue.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % 360) / 360
    }

    /// Default estimate of seconds saved by one count, for "time saved". Editable in the app.
    var defaultSecondsSaved: Double {
        switch self {
        case .pasteLens: 6       // finding and re-copying something
        case .snagAnything: 20   // a capture plus markup by hand
        case .textLens: 45       // retyping the text in an image
        case .toolHUD: 3         // hunting for an app or tool
        case .aiAutoComplete: 1.2 // one word at ~50 wpm
        case .jumpFolder: 5      // clicking through folders in a dialog
        case .cotypist: 1.2 // one completed word, like AIAutoComplete
        case .fluidVoice: 0.8 // one word spoken instead of typed (~50 wpm typed vs. ~150 spoken)
        default: 0
        }
    }
}

/// The names of picked apps, known only from what the Macs publish (encrypted) or, on the
/// Mac that tracks them, from its own list. Kept here so `HabitApp.name` can find them.
enum TimeInFront {
    static let prefix = "front_"
    nonisolated(unsafe) private static var registry: [String: String] = [:]
    private static let lock = NSLock()

    static func names() -> [String: String] { lock.withLock { registry } }

    static func register(_ key: String, name: String) {
        guard key.hasPrefix(prefix) || key.hasPrefix(HabitApp.loggedPrefix), !name.isEmpty else { return }
        lock.withLock { registry[key] = name }
    }

    static func register(_ devices: [DeviceCounts]) {
        for d in devices { if let n = d.appName { register(d.app.rawValue, name: n) } }
    }
}

/// One app's daily counts from one Mac: exactly what a Mac app publishes to CloudKit.
struct DeviceCounts: Codable, Hashable, Sendable {
    var app: HabitApp
    /// The app's name, for picked apps only (the known apps have theirs built in).
    var appName: String? = nil
    var deviceID: String
    var deviceName: String
    var updated: Date
    /// "yyyy-MM-dd" → count, in the publishing Mac's local calendar.
    var days: [String: Int]
}

/// Everything the app and the widget show, saved in the App Group.
struct HabitSnapshot: Codable, Sendable {
    var devices: [DeviceCounts]
    var fetched: Date
    var isSample: Bool

    /// The Macs that have published anything, by ID, sorted by name.
    var macs: [(id: String, name: String)] {
        var seen: [String: String] = [:]
        for d in devices { seen[d.deviceID] = d.deviceName }
        return seen.map { ($0.key, $0.value) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Combined per-day, per-app totals, filtered to one app and/or one Mac.
    func days(app: HabitApp? = nil, deviceID: String? = nil) -> HabitDays {
        var result: [String: [HabitApp: Int]] = [:]
        for d in devices {
            if let app, d.app != app { continue }
            if let deviceID, d.deviceID != deviceID { continue }
            for (key, count) in d.days where count > 0 {
                result[key, default: [:]][d.app, default: 0] += count
            }
        }
        return HabitDays(byDay: result)
    }
}

enum DayKey {
    static func formatter(_ calendar: Calendar = .current) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    static let shared = formatter()
    static func key(_ date: Date) -> String { shared.string(from: date) }
    static func date(_ key: String) -> Date? { shared.date(from: key) }
}

/// Per-day totals plus the habit numbers the views show.
struct HabitDays: Sendable {
    var byDay: [String: [HabitApp: Int]]
    /// Each app's usual active day (median count). The apps count different things (one
    /// paste vs. one autocompleted word), so days are compared in "usual days", not raw counts.
    let typical: [HabitApp: Double]

    init(byDay: [String: [HabitApp: Int]]) {
        self.byDay = byDay
        var perApp: [HabitApp: [Int]] = [:]
        for counts in byDay.values { for (app, n) in counts where n > 0 { perApp[app, default: []].append(n) } }
        typical = perApp.mapValues { counts in
            let s = counts.sorted()
            return Double(max(1, s[s.count / 2]))
        }
    }

    func total(_ date: Date) -> Int { byDay[DayKey.key(date)]?.values.reduce(0, +) ?? 0 }
    func perApp(_ date: Date) -> [HabitApp: Int] { byDay[DayKey.key(date)] ?? [:] }

    /// How busy a day was, in usual days: 1.0 for one app at its median, 2.0 for two, etc.
    func score(_ date: Date) -> Double {
        perApp(date).reduce(0) { $0 + Double($1.value) / (typical[$1.key] ?? 1) }
    }

    /// The app that was furthest above its usual that day, for the cell's tint.
    func dominant(_ date: Date) -> HabitApp? {
        perApp(date).max { a, b in
            let x = Double(a.value) / (typical[a.key] ?? 1), y = Double(b.value) / (typical[b.key] ?? 1)
            return x < y || (x == y && a.key.rawValue > b.key.rawValue)
        }?.key
    }

    /// Intensity 0–4: 0 is nothing; 1–4 are quartiles of the active days in the window,
    /// so one huge day doesn't wash out the rest.
    func levels(in dates: [Date]) -> [Date: Int] {
        let totals = dates.map { score($0) }
        let active = totals.filter { $0 > 0 }.sorted()
        guard !active.isEmpty else { return Dictionary(uniqueKeysWithValues: dates.map { ($0, 0) }) }
        func q(_ p: Double) -> Double { active[min(active.count - 1, Int(Double(active.count - 1) * p))] }
        let (q1, q2, q3) = (q(0.25), q(0.5), q(0.75))
        var out: [Date: Int] = [:]
        for (date, t) in zip(dates, totals) {
            out[date] = t == 0 ? 0 : t <= q1 ? 1 : t <= q2 ? 2 : t <= q3 ? 3 : 4
        }
        return out
    }

    /// Days in a row with any use, ending today, or yesterday if today has nothing yet.
    func currentStreak(today: Date = .now, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: today)
        if total(day) == 0 { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var n = 0
        while total(day) > 0 {
            n += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    func bestStreak(calendar: Calendar = .current) -> Int {
        let dates = byDay.keys.compactMap(DayKey.date).filter { total($0) > 0 }.sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in dates {
            if let p = prev, calendar.dateComponents([.day], from: p, to: d).day == 1 { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    /// Average score per active day over the last `window` days, not counting today.
    func averageScore(window: Int = 30, today: Date = .now, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: today)
        let scores = (1...window).map { score(calendar.date(byAdding: .day, value: -$0, to: start)!) }.filter { $0 > 0 }
        return scores.isEmpty ? 0 : scores.reduce(0, +) / Double(scores.count)
    }

    /// Average count per active day over the last `window` days, not counting today.
    func dailyAverage(window: Int = 30, today: Date = .now, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: today)
        let totals = (1...window).map { total(calendar.date(byAdding: .day, value: -$0, to: start)!) }.filter { $0 > 0 }
        return totals.isEmpty ? 0 : Double(totals.reduce(0, +)) / Double(totals.count)
    }

    /// Today as a share of an average active day (1.0 = average), comparable across apps.
    func todayVersusAverage(today: Date = .now) -> Double {
        let avg = averageScore(today: today)
        return avg > 0 ? score(today) / avg : 0
    }

    /// Average score per weekday (index 0 = Sunday) over the last `weeks` weeks.
    func weekdayAverages(weeks: Int = 12, today: Date = .now, calendar: Calendar = .current) -> [Double] {
        var sums = Array(repeating: 0.0, count: 7)
        let start = calendar.startOfDay(for: today)
        for i in 0..<(weeks * 7) {
            let d = calendar.date(byAdding: .day, value: -i, to: start)!
            sums[calendar.component(.weekday, from: d) - 1] += score(d)
        }
        return sums.map { $0 / Double(weeks) }
    }

    /// Total counts per app over the last `days` days.
    func appTotals(days: Int, today: Date = .now, calendar: Calendar = .current) -> [HabitApp: Int] {
        var out: [HabitApp: Int] = [:]
        let start = calendar.startOfDay(for: today)
        for i in 0..<days {
            for (app, n) in perApp(calendar.date(byAdding: .day, value: -i, to: start)!) { out[app, default: 0] += n }
        }
        return out
    }

    /// Estimated seconds saved over the last `days` days.
    func secondsSaved(days: Int, factors: [HabitApp: Double], today: Date = .now) -> Double {
        appTotals(days: days, today: today).filter { $0.key.savesTime }.reduce(0) { $0 + Double($1.value) * (factors[$1.key] ?? $1.key.defaultSecondsSaved) }
    }
}

enum Format {
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) min" }
        let h = Double(minutes) / 60
        return h < 10 ? String(format: "%.1f h", h) : "\(Int(h.rounded())) h"
    }

    static func count(_ n: Int) -> String {
        n >= 10_000 ? String(format: "%.0fk", Double(n) / 1000) : n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)"
    }
}
