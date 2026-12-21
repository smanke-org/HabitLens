import AppKit
import CloudKit
import CryptoKit
import Foundation
import IOKit
import SQLite3
import SystemConfiguration
import os

let measuredLog = Logger(subsystem: "com.smanke.HabitLensMac", category: "measured")

/// Apps that can't publish their own counts (Scrivener, Chrome, Safari). HabitLens for Mac
/// reads their files once the person picks them, works out a count per day, and publishes
/// it to CloudKit exactly like a publishing app would, so the iPhone sees no difference.
///
/// Every file comes from an open panel and is kept as a bookmark (security-scoped where it
/// can be: earlier versions were sandboxed, and their bookmarks still resolve). Bookmarks
/// describe this Mac's files, so they never sync. Only per-day numbers leave the Mac.
@Observable
@MainActor
final class MeasuredApps {
    static let shared = MeasuredApps()

    struct Status: Equatable {
        var today = 0
        var total = 0
        var days = 0
        var error: String?
        var counting = false
    }

    private(set) var status: [HabitApp: Status] = [:]
    private(set) var locations: [HabitApp: [URL]] = [:]
    private var lastSent: [HabitApp: [String: Int]] = [:]
    private var timer: Timer?
    private var zoneReady = false
    private let defaults = UserDefaults.standard

    private init() {
        for app in HabitApp.known where app.isMeasuredHere && !app.isSitesCount && !app.isMeeting { locations[app] = resolve(app) }
        for app in Self.browsers { sitesSeen[app] = countsSites(app) }
    }

    /// The apps that can count pages or different websites.
    private static var browsers: [HabitApp] { HabitApp.known.filter { $0.sitesCounterpart != nil && !$0.isSitesCount } }

    /// Pages or websites, per browser: synced between Macs (`SettingsSync`), unlike the files.
    static var syncedKeys: [String] { browsers.map(sitesKey) }
    private static func sitesKey(_ app: HabitApp) -> String { "measured.\(app.rawValue).sites" }

    /// The pages-or-websites choice as last acted on, to notice one another Mac made.
    private var sitesSeen: [HabitApp: Bool] = [:]

    /// Settings sync wrote another Mac's choices: a browser that changed between pages and
    /// websites drops the record it sent under the old key and counts again.
    /// Reads the chosen files again (the agent does, after the window app changes them).
    func reloadLocations() {
        for app in HabitApp.known where app.isMeasuredHere && !app.isSitesCount && !app.isMeeting { locations[app] = resolve(app) }
    }

    func reloadSyncedChoices() {
        for app in Self.browsers {
            let now = countsSites(app)
            guard let before = sitesSeen[app], before != now else { continue }
            sitesSeen[app] = now
            let oldKey = before ? (app.sitesCounterpart ?? app) : app
            if isOn(app) { deleteRecord(oldKey) }
            lastSent[oldKey] = nil
            status[app] = nil
            if isOn(app) { Task { await refresh(only: app) } }
        }
    }

    // MARK: Turning apps on and off

    func isOn(_ app: HabitApp) -> Bool { !(locations[app] ?? []).isEmpty }

    /// Where the open panel starts, and what it asks for.
    private func panelInfo(_ app: HabitApp) -> (start: URL, message: String, multiple: Bool) {
        let home = Self.realHome
        switch app {
        case .scrivener:
            return (home, "Choose your Scrivener projects, or the folders that hold them.", true)
        case .chrome:
            return (home.appending(path: "Library/Application Support/Google/Chrome"),
                    "Choose the Chrome folder (it's already selected), then click Choose. HabitLens reads only how many pages you visit each day.", false)
        case .safari:
            return (home.appending(path: "Library/Safari"),
                    "Choose the Safari folder (it's already selected), then click Choose. HabitLens reads only how many pages you visit each day.", false)
        case .messages:
            return (home.appending(path: "Library/Messages"),
                    "Choose the Messages folder (it's already selected), then click Choose. HabitLens reads only how many messages you send each day.", false)
        case .fluidVoice:
            return (home.appending(path: "Library/Application Support/FluidVoice"),
                    "Choose FluidVoice's folder (it's already selected), then click Choose. HabitLens counts only how many words you dictate each day, never what you said.", false)
        case .cotypist:
            return (home.appending(path: "Library/Application Support/app.cotypist.Cotypist"),
                    "Choose Cotypist's folder (it's already selected), then click Choose. HabitLens reads only how many words it completes each day.", false)
        default:
            return (home, "", false)
        }
    }

    /// Asks for the app's files and, if the person picks some, starts counting.
    func choose(_ app: HabitApp) {
        let info = panelInfo(app)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = app == .scrivener   // a .scriv project is a package
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = info.multiple
        panel.message = info.message
        panel.prompt = "Choose"
        panel.showsHiddenFiles = true
        panel.directoryURL = info.start
        let response = panel.runModal()
        measuredLog.notice("choose \(app.rawValue, privacy: .public): response \(response.rawValue) urls \(panel.urls.map(\.path), privacy: .public)")
        guard response == .OK, !panel.urls.isEmpty else { return }
        let bookmarks = panel.urls.compactMap(Self.bookmark)
        defaults.set(bookmarks, forKey: key(app))
        locations[app] = panel.urls
        lastSent[app] = nil
        Task { await refresh(only: app) }
    }

    /// Stops counting the app and removes this Mac's record for it.
    /// Removes this Mac's record for an app.
    func deleteRecord(_ app: HabitApp) {
        guard HabitCloud.isEnabled else { return }
        Task { _ = try? await database.modifyRecords(saving: [], deleting: [HabitRecord.recordID(app: app.rawValue, deviceID: Self.deviceID)]) }
    }

    func turnOff(_ app: HabitApp) {
        defaults.removeObject(forKey: key(app))
        locations[app] = []
        status[app] = nil
        lastSent[app] = nil
        deleteRecord(publishedKey(app))
    }

    private func key(_ app: HabitApp) -> String { "measured.\(app.rawValue).bookmarks" }

    /// A read-only security-scoped bookmark, or a plain one if the system won't make that
    /// (HabitLens isn't sandboxed, so a plain bookmark reads the files just as well).
    private static func bookmark(_ url: URL) -> Data? {
        (try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                               includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
    }

    private func resolve(_ app: HabitApp) -> [URL] {
        let stored = defaults.array(forKey: key(app)) as? [Data] ?? []
        var fresh: [Data] = []
        var urls: [URL] = []
        for data in stored {
            var stale = false
            // Security-scoped first (what the sandboxed versions saved), then plain.
            guard let url = (try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale))
                    ?? (try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)) else {
                measuredLog.error("\(app.rawValue, privacy: .public): a bookmark no longer resolves")
                continue
            }
            urls.append(url)
            fresh.append(stale ? (Self.bookmark(url) ?? data) : data)
        }
        if fresh != stored { defaults.set(fresh, forKey: key(app)) }
        return urls
    }

    // MARK: Counting and publishing

    /// Recounts every app that's on every 15 minutes while HabitLens runs.
    func start() {
        Task { await refresh() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            Task { @MainActor in await MeasuredApps.shared.refresh() }
        }
    }

    /// Whether a browser is counted by different websites rather than pages.
    func countsSites(_ app: HabitApp) -> Bool { defaults.bool(forKey: Self.sitesKey(app)) }

    /// The key a browser's counts go out under: its own, or its websites count.
    func publishedKey(_ app: HabitApp) -> HabitApp {
        countsSites(app) ? (app.sitesCounterpart ?? app) : app
    }

    func setCountsSites(_ on: Bool, for app: HabitApp) {
        guard on != countsSites(app) else { return }
        deleteRecord(publishedKey(app))
        lastSent[publishedKey(app)] = nil
        defaults.set(on, forKey: Self.sitesKey(app))
        sitesSeen[app] = on
        status[app] = nil
        Task { await refresh(only: app) }
    }

    func refresh(only: HabitApp? = nil) async {
        for app in HabitApp.known where app.isMeasuredHere && !app.isSitesCount && !app.isMeeting && (only == nil || only == app) {
            let urls = locations[app] ?? []
            guard !urls.isEmpty else { continue }
            if status[app] == nil { status[app] = Status(counting: true) }
            measuredLog.notice("counting \(app.rawValue, privacy: .public) in \(urls.map(\.path), privacy: .public)")
            let sites = countsSites(app)
            let result = await Task.detached(priority: .utility) { Result { try Self.count(app, in: urls, sites: sites) } }.value
            switch result {
            case .success(let days):
                measuredLog.notice("\(app.rawValue, privacy: .public): \(days.count) days")
                let today = days[DayKey.key(.now)] ?? 0
                status[app] = Status(today: today, total: days.values.reduce(0, +), days: days.count)
                await publish(publishedKey(app), days: days)
            case .failure(let error):
                measuredLog.error("\(app.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                status[app] = Status(error: error.localizedDescription)
            }
        }
    }

    private var database: CKDatabase { CKContainer(identifier: HabitRecord.containerID).privateCloudDatabase }

    func publish(_ app: HabitApp, days all: [String: Int], appName: String? = nil) async {
        guard HabitCloud.isEnabled else { return }
        let days = HabitRecord.trimmed(all)
        guard days != lastSent[app] else { return }
        let record = CKRecord(recordType: HabitRecord.recordType, recordID: HabitRecord.recordID(app: app.rawValue, deviceID: Self.deviceID))
        do {
            try HabitRecord.fill(record, app: app.rawValue, deviceID: Self.deviceID, deviceName: Self.deviceName, days: days, appName: appName)
            if !zoneReady {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: HabitRecord.zoneID)], deleting: [])
                zoneReady = true
            }
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            lastSent[app] = days
        } catch {
            zoneReady = false
            status[app]?.error = "Couldn't send to iCloud: \(error.localizedDescription)"
        }
    }

    // MARK: Readers (off the main actor)

    struct ReadError: LocalizedError {
        var errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    nonisolated static func count(_ app: HabitApp, in urls: [URL], sites: Bool = false) throws -> [String: Int] {
        // Only bookmarks made while sandboxed carry a scope; plain URLs read without one.
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        switch app {
        case .scrivener: return try Scrivener.wordsWritten(in: urls)
        case .chrome: return try sites ? Browser.chromeSites(in: urls) : Browser.chromeVisits(in: urls)
        case .safari: return try sites ? Browser.safariSites(in: urls) : Browser.safariVisits(in: urls)
        case .messages: return try Browser.messagesSent(in: urls)
        case .cotypist: return try Cotypist.wordsCompleted(in: urls)
        case .fluidVoice: return try Browser.wordsDictated(in: urls)
        default: return [:]
        }
    }

    // MARK: This Mac (the same ID HabitPublisher uses, so HabitLens combines per Mac)

    nonisolated static let deviceID: String = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let uuid = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String ?? Host.current().name ?? "unknown"
        let digest = SHA256.hash(data: Data("HabitLens:\(uuid)".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }()

    nonisolated static var deviceName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    /// The real home folder (also right when run sandboxed, where the home folder is the container's).
    nonisolated static var realHome: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return URL(fileURLWithPath: String(cString: dir)) }
        return FileManager.default.homeDirectoryForCurrentUser
    }
}

// MARK: - Scrivener

/// Scrivener 3 keeps a per-day log in each project, Files/writing.history:
/// `<Day dwc="334" owc="0" …>2020-03-20</Day>`, where dwc is the change in the draft's word
/// count that day and owc the change outside the draft. Words written is the day's growth;
/// a day of cutting counts as nothing rather than below zero.
enum Scrivener {
    static func wordsWritten(in urls: [URL]) throws -> [String: Int] {
        let projects = urls.flatMap(findProjects)
        guard !projects.isEmpty else { throw MeasuredApps.ReadError("No Scrivener projects found there.") }
        var out: [String: Int] = [:]
        var readAny = false
        for project in projects {
            let file = project.appending(path: "Files/writing.history")
            guard let data = try? Data(contentsOf: file) else { continue }
            readAny = true
            for (day, words) in parse(data) where words > 0 { out[day, default: 0] += words }
        }
        guard readAny else { throw MeasuredApps.ReadError("These projects have no writing history yet. Scrivener 3 starts one as you write.") }
        return out
    }

    /// The .scriv packages at or under `url`, a few folders deep.
    static func findProjects(_ url: URL) -> [URL] {
        if url.pathExtension == "scriv" { return [url] }
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [URL] = []
        for case let item as URL in walker {
            if walker.level > 5 { walker.skipDescendants(); continue }
            if item.pathExtension == "scriv" { found.append(item); walker.skipDescendants() }
        }
        return found
    }

    static func parse(_ data: Data) -> [String: Int] {
        final class Delegate: NSObject, XMLParserDelegate {
            var out: [String: Int] = [:]
            var words = 0
            var text = ""
            func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
                guard name == "Day" else { return }
                words = (Int(attributes["dwc"] ?? "") ?? 0) + (Int(attributes["owc"] ?? "") ?? 0)
                text = ""
            }
            func parser(_ p: XMLParser, foundCharacters string: String) { text += string }
            func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
                guard name == "Day" else { return }
                let day = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if day.count == 10 { out[day, default: 0] += max(0, words) }
            }
        }
        let parser = XMLParser(data: data)
        let delegate = Delegate()
        parser.delegate = delegate
        parser.parse()
        return delegate.out
    }
}

// MARK: - Cotypist

/// Cotypist keeps completionStats.json: perDay → "yyyy-MM-dd" → short/long → wordCountTotal.
enum Cotypist {
    static func wordsCompleted(in urls: [URL]) throws -> [String: Int] {
        guard let root = urls.first else { return [:] }
        let file = root.lastPathComponent == "completionStats.json" ? root : root.appending(path: "completionStats.json")
        guard let data = try? Data(contentsOf: file) else {
            throw MeasuredApps.ReadError("No Cotypist stats in that folder. Choose …/Application Support/app.cotypist.Cotypist.")
        }
        struct Kind: Decodable { var wordCountTotal: Int? }
        struct Stats: Decodable { var perDay: [String: [String: Kind]] }
        guard let stats = try? JSONDecoder().decode(Stats.self, from: data) else {
            throw MeasuredApps.ReadError("Cotypist's stats file has an unexpected layout.")
        }
        var out: [String: Int] = [:]
        for (day, kinds) in stats.perDay {
            let n = kinds.values.reduce(0) { $0 + ($1.wordCountTotal ?? 0) }
            if n > 0 { out[day] = n }
        }
        return out
    }
}

// MARK: - Browsers

/// Pages visited per day, from the browsers' own history databases. The browsers keep them
/// open and locked, so each is copied (with its journal) to a temporary folder first.
enum Browser {
    /// The Chrome History files in the chosen folder: one per profile.
    static func chromeHistories(_ urls: [URL]) throws -> [URL] {
        guard let root = urls.first else { return [] }
        let fm = FileManager.default
        var histories: [URL] = []
        if fm.fileExists(atPath: root.appending(path: "History").path) { histories.append(root.appending(path: "History")) }
        for item in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            let h = item.appending(path: "History")
            if fm.fileExists(atPath: h.path) { histories.append(h) }
        }
        guard !histories.isEmpty else { throw MeasuredApps.ReadError("No Chrome history in that folder. Choose …/Application Support/Google/Chrome.") }
        return histories
    }

    /// Different websites a day in Chrome, across profiles: sites are counted by host, so
    /// several pages on one site count once and a site visited in two profiles counts once.
    static func chromeSites(in urls: [URL]) throws -> [String: Int] {
        var hosts: [String: Set<String>] = [:]
        for h in try chromeHistories(urls) {
            try rows(h, """
                SELECT date(v.visit_time / 1000000 - 11644473600, 'unixepoch', 'localtime'), u.url
                FROM visits v JOIN urls u ON u.id = v.url WHERE (v.transition & 536870912) != 0
                """) { day, url in if let host = site(url) { hosts[day, default: []].insert(host) } }
        }
        return hosts.mapValues(\.count)
    }

    /// Different websites a day in Safari on this Mac.
    static func safariSites(in urls: [URL]) throws -> [String: Int] {
        guard let root = urls.first else { return [:] }
        let db = root.lastPathComponent == "History.db" ? root : root.appending(path: "History.db")
        guard FileManager.default.isReadableFile(atPath: db.path) else {
            throw MeasuredApps.ReadError("Can't read Safari's history. Give HabitLens Full Disk Access in System Settings › Privacy & Security, then try again.")
        }
        var hosts: [String: Set<String>] = [:]
        try rows(db, """
            SELECT date(v.visit_time + 978307200, 'unixepoch', 'localtime'), i.url
            FROM history_visits v JOIN history_items i ON i.id = v.history_item
            WHERE v.origin = 0 AND v.redirect_destination IS NULL
            """) { day, url in if let host = site(url) { hosts[day, default: []].insert(host) } }
        return hosts.mapValues(\.count)
    }

    /// A web address's site: its host, lowercased, without "www.". Not web pages (files,
    /// the browser's own pages) give nil.
    static func site(_ url: String) -> String? {
        guard let c = URLComponents(string: url), c.scheme == "http" || c.scheme == "https",
              var host = c.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Chrome: every profile's History. visit_time is microseconds since 1601. A visit with the
    /// chain-end bit (0x20000000) is the page a navigation ended on, so redirects count once.
    static func chromeVisits(in urls: [URL]) throws -> [String: Int] {
        let histories = try chromeHistories(urls)
        var out: [String: Int] = [:]
        for h in histories {
            let rows = try query(h, """
                SELECT date(visit_time / 1000000 - 11644473600, 'unixepoch', 'localtime'), COUNT(*)
                FROM visits WHERE (transition & 536870912) != 0 GROUP BY 1
                """)
            for (day, n) in rows { out[day, default: 0] += n }
        }
        return out
    }

    /// Safari: History.db. visit_time is seconds since 2001. origin 0 is this Mac (others came
    /// over iCloud from other devices); a visit that redirected elsewhere isn't counted.
    static func safariVisits(in urls: [URL]) throws -> [String: Int] {
        guard let root = urls.first else { return [:] }
        let db = root.lastPathComponent == "History.db" ? root : root.appending(path: "History.db")
        guard FileManager.default.isReadableFile(atPath: db.path) else {
            throw MeasuredApps.ReadError("Can't read Safari's history. Give HabitLens Full Disk Access in System Settings › Privacy & Security, then try again.")
        }
        return try query(db, """
            SELECT date(visit_time + 978307200, 'unixepoch', 'localtime'), COUNT(*)
            FROM history_visits WHERE origin = 0 AND redirect_destination IS NULL GROUP BY 1
            """)
    }

    /// Messages: chat.db. date is nanoseconds since 2001 (seconds on very old Macs). Counts
    /// messages you sent, leaving out tapbacks and group events (renames, people added).
    static func messagesSent(in urls: [URL]) throws -> [String: Int] {
        guard let root = urls.first else { return [:] }
        let db = root.lastPathComponent == "chat.db" ? root : root.appending(path: "chat.db")
        guard FileManager.default.isReadableFile(atPath: db.path) else {
            throw MeasuredApps.ReadError("Can't read your messages. Give HabitLens Full Disk Access in System Settings › Privacy & Security, then try again.")
        }
        return try query(db, """
            SELECT date((CASE WHEN date > 100000000000 THEN date / 1000000000 ELSE date END) + 978307200, 'unixepoch', 'localtime'), COUNT(*)
            FROM message WHERE is_from_me = 1 AND associated_message_type = 0 AND item_type = 0 GROUP BY 1
            """)
    }

    /// FluidVoice: TranscriptionHistory.sqlite3, one JSON payload per dictation with a
    /// timestamp (seconds since 2001). Words are counted in the final text, then dropped.
    static func wordsDictated(in urls: [URL]) throws -> [String: Int] {
        guard let root = urls.first else { return [:] }
        let db = root.lastPathComponent.hasPrefix("TranscriptionHistory") ? root : root.appending(path: "TranscriptionHistory.sqlite3")
        guard FileManager.default.fileExists(atPath: db.path) else {
            throw MeasuredApps.ReadError("No FluidVoice history in that folder. Choose …/Application Support/FluidVoice.")
        }
        var out: [String: Int] = [:]
        try rows(db, """
            SELECT date(json_extract(CAST(payload AS TEXT), '$.timestamp') + 978307200, 'unixepoch', 'localtime'),
                   COALESCE(NULLIF(json_extract(CAST(payload AS TEXT), '$.processedText'), ''), json_extract(CAST(payload AS TEXT), '$.rawText'))
            FROM history
            """) { day, text in
            var n = 0
            text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
            out[day, default: 0] += n
        }
        return out.filter { $0.value > 0 }
    }

    /// Runs a (day, count) query on a copy of the database.
    static func query(_ db: URL, _ sql: String) throws -> [String: Int] {
        var out: [String: Int] = [:]
        try rows(db, sql, count: { day, n in out[day] = n }, text: { _, _ in }, wantsText: false)
        return out
    }

    /// Runs a (day, text) query on a copy of the database, row by row.
    static func rows(_ db: URL, _ sql: String, _ each: (String, String) -> Void) throws {
        try rows(db, sql, count: { _, _ in }, text: each, wantsText: true)
    }

    private static func rows(_ db: URL, _ sql: String, count: (String, Int) -> Void, text: (String, String) -> Void, wantsText: Bool) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "HabitLens-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let copy = dir.appending(path: "copy.db")
        do { try fm.copyItem(at: db, to: copy) } catch {
            throw MeasuredApps.ReadError("Can't read \(db.lastPathComponent): \(error.localizedDescription)")
        }
        for suffix in ["-wal", "-journal"] {
            let side = URL(fileURLWithPath: db.path + suffix)
            if fm.fileExists(atPath: side.path) { try? fm.copyItem(at: side, to: URL(fileURLWithPath: copy.path + suffix)) }
        }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(copy.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let handle else {
            throw MeasuredApps.ReadError("Can't open \(db.lastPathComponent).")
        }
        defer { sqlite3_close(handle) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw MeasuredApps.ReadError("Unexpected \(db.lastPathComponent) layout: \(String(cString: sqlite3_errmsg(handle)))")
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let c = sqlite3_column_text(stmt, 0) else { continue }
            let day = String(cString: c)
            if wantsText {
                if let t = sqlite3_column_text(stmt, 1) { text(day, String(cString: t)) }
            } else {
                count(day, Int(sqlite3_column_int64(stmt, 1)))
            }
        }
    }
}
