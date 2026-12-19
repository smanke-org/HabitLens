import Foundation
import SwiftUI

/// The Mac apps whose Activity counts HabitLens combines.
enum HabitApp: String, CaseIterable, Codable, Identifiable, Sendable {
    case pasteLens, snagAnything, textLens, toolHUD, aiAutoComplete

    var id: String { rawValue }

    var name: String {
        switch self {
        case .pasteLens: "PasteLens"
        case .snagAnything: "SnagAnything"
        case .textLens: "TextLens"
        case .toolHUD: "ToolHUD"
        case .aiAutoComplete: "AIAutoComplete"
        }
    }

    /// What one count means, plural.
    var unit: String {
        switch self {
        case .pasteLens: "pastes"
        case .snagAnything: "captures"
        case .textLens: "scans"
        case .toolHUD: "launches"
        case .aiAutoComplete: "words"
        }
    }

    var symbol: String {
        switch self {
        case .pasteLens: "doc.on.clipboard"
        case .snagAnything: "camera.viewfinder"
        case .textLens: "text.viewfinder"
        case .toolHUD: "circle.hexagongrid"
        case .aiAutoComplete: "text.cursor"
        }
    }

    var color: Color {
        switch self {
        case .pasteLens: Color(red: 0.20, green: 0.62, blue: 0.96)
        case .snagAnything: Color(red: 0.96, green: 0.42, blue: 0.27)
        case .textLens: Color(red: 0.30, green: 0.78, blue: 0.47)
        case .toolHUD: Color(red: 0.66, green: 0.42, blue: 0.95)
        case .aiAutoComplete: Color(red: 0.98, green: 0.74, blue: 0.20)
        }
    }

    /// Default estimate of seconds saved by one count, for "time saved". Editable in the app.
    var defaultSecondsSaved: Double {
        switch self {
        case .pasteLens: 6       // finding and re-copying something
        case .snagAnything: 20   // a capture plus markup by hand
        case .textLens: 45       // retyping the text in an image
        case .toolHUD: 3         // hunting for an app or tool
        case .aiAutoComplete: 1.2 // one word at ~50 wpm
        }
    }
}

/// One app's daily counts from one Mac: exactly what a Mac app publishes to CloudKit.
struct DeviceCounts: Codable, Hashable, Sendable {
    var app: HabitApp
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
        appTotals(days: days, today: today).reduce(0) { $0 + Double($1.value) * (factors[$1.key] ?? $1.key.defaultSecondsSaved) }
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
