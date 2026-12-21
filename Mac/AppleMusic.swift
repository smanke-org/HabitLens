import AppKit
import iTunesLibrary
import Observation

/// Apple Music: minutes listened, songs played and different artists heard, per day.
///
/// The Music library keeps a play count per song, not a history, so HabitLens keeps the
/// counts it last saw and turns each rise into plays on the day it notices them. A song
/// played on the iPhone counts once its play count reaches this Mac's library (iCloud
/// Music Library or a sync). Before the first look there's no baseline: each song's last
/// played day counts as one play, so earlier days are a floor, not the full picture.
///
/// The app and the background agent can both run; the counts and the snapshot live in one
/// file, read and written under a lock, so a play is counted once.
@Observable
@MainActor
final class AppleMusicSource {
    static let shared = AppleMusicSource()
    static let enabledKey = "appleMusic.enabled"

    private(set) var enabled: Bool = UserDefaults.standard.bool(forKey: AppleMusicSource.enabledKey)

    /// Turns counting on or off and saves it right away. A plain method, not a property
    /// observer, so a click in Settings always reaches UserDefaults.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        enabled = on
        Diagnostics.note("Apple Music: turned \(on ? "on" : "off") in Settings")
        if on { Task { await refresh() } }
    }
    private(set) var counting = false
    private(set) var error: String?
    private(set) var minutesToday = 0
    private(set) var songsToday = 0
    private(set) var artistsToday = 0
    private(set) var daysOfHistory = 0
    @ObservationIgnored private var timer: Timer?

    /// Counts at launch and every 10 minutes, when it's turned on. The timer always runs, so
    /// the background agent notices when the app turns counting on.
    func start() {
        Task { await refresh() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in
            Task { @MainActor in await AppleMusicSource.shared.refresh() }
        }
    }

    func refresh() async {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        guard enabled, !counting else { return }
        Diagnostics.note("Apple Music: reading the library")
        counting = true
        defer { counting = false }
        let result = await Task.detached(priority: .utility) { Result { try MusicLog.update() } }.value
        switch result {
        case .success(let log):
            let today = DayKey.key(.now)
            minutesToday = (log.seconds[today] ?? 0) / 60
            songsToday = log.songs[today] ?? 0
            artistsToday = log.artists[today]?.count ?? 0
            daysOfHistory = log.songs.count
            error = nil
            await MeasuredApps.shared.publish(.musicMinutes, days: log.seconds.mapValues { $0 / 60 })
            await MeasuredApps.shared.publish(.musicSongs, days: log.songs)
            await MeasuredApps.shared.publish(.musicArtists, days: log.artists.mapValues(\.count))
        case .failure(let failure):
            error = failure.localizedDescription
            Diagnostics.note("Apple Music: \(failure.localizedDescription)")
        }
    }
}

/// The per-day counts and the last play counts seen, kept in Application Support.
struct MusicLog: Codable {
    var seconds: [String: Int] = [:]
    var songs: [String: Int] = [:]
    var artists: [String: Set<String>] = [:]
    /// Song persistent ID → its play count when last looked at.
    var playCounts: [String: Int] = [:]
    var started = false

    enum Failure: LocalizedError {
        case noLibrary(String)
        var errorDescription: String? {
            switch self {
            case .noLibrary(let why):
                "Couldn't read the Music library (\(why)). Allow HabitLens in System Settings › Privacy & Security › Media & Apple Music."
            }
        }
    }

    static var url: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "HabitLens", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appending(path: "AppleMusic.json")
    }

    /// Reads the library, adds new plays to today, saves and returns the log.
    static func update() throws -> MusicLog {
        let library: ITLibrary
        do { library = try ITLibrary(apiVersion: "1.0") } catch { throw Failure.noLibrary(error.localizedDescription) }
        let lockPath = url.path + ".lock"
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }

        var log = (try? JSONDecoder().decode(MusicLog.self, from: Data(contentsOf: url))) ?? MusicLog()
        let today = DayKey.key(.now)
        for item in library.allMediaItems where item.mediaKind == .kindSong {
            let id = item.persistentID.stringValue
            let count = item.playCount
            let artist = (item.artist?.name ?? item.album.albumArtist ?? "").trimmingCharacters(in: .whitespaces)
            let seconds = Int(item.totalTime / 1000)
            if !log.started {
                // No baseline yet: one play on the day each song was last played.
                if count > 0, let last = item.lastPlayedDate {
                    log.add(day: DayKey.key(last), plays: 1, seconds: seconds, artist: artist)
                }
            } else if count > (log.playCounts[id] ?? 0) {
                log.add(day: today, plays: count - (log.playCounts[id] ?? 0), seconds: seconds, artist: artist)
            }
            log.playCounts[id] = count
        }
        log.started = true
        if let data = try? JSONEncoder().encode(log) { try? data.write(to: url, options: .atomic) }
        return log
    }

    mutating func add(day: String, plays: Int, seconds length: Int, artist: String) {
        songs[day, default: 0] += plays
        seconds[day, default: 0] += plays * length
        if !artist.isEmpty { artists[day, default: []].insert(artist) }
    }
}
