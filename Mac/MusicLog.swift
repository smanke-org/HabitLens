import Foundation
import iTunesLibrary

/// The per-day counts and the last play counts seen, kept in Application Support.
struct MusicLog: Codable {
    var seconds: [String: Int] = [:]
    var songs: [String: Int] = [:]
    var artists: [String: Set<String>] = [:]
    /// Song persistent ID → its play count when last looked at.
    var playCounts: [String: Int] = [:]
    var started = false
    /// The account's recently played list as last seen, newest first; nil before the first look.
    var recent: [RecentlyPlayed.Play]?
    /// When the fetch behind `recent` finished, so an answer asked for earlier isn't applied later.
    var recentFetched: Date?
    /// When the first list was fetched. Plays before that come only from the library.
    var recentStarted: Date?
    /// Plays one source has counted and the other may still report. See `credit`.
    var credits: [Credit] = []

    struct Credit: Codable, Equatable {
        var key: String
        var fromLibrary: Bool
        var day: String
    }

    init() {}

    /// Files from before 1.1.6 have no `recent` or `credits`; they must keep loading, or the
    /// counted days would start over.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seconds = try c.decode([String: Int].self, forKey: .seconds)
        songs = try c.decode([String: Int].self, forKey: .songs)
        artists = try c.decode([String: Set<String>].self, forKey: .artists)
        playCounts = try c.decode([String: Int].self, forKey: .playCounts)
        started = try c.decode(Bool.self, forKey: .started)
        recent = try c.decodeIfPresent([RecentlyPlayed.Play].self, forKey: .recent)
        recentFetched = try c.decodeIfPresent(Date.self, forKey: .recentFetched)
        recentStarted = try c.decodeIfPresent(Date.self, forKey: .recentStarted)
        credits = try c.decodeIfPresent([Credit].self, forKey: .credits) ?? []
    }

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

    /// Reads the library and saves the log with new plays added.
    static func updateFromLibrary() throws -> MusicLog {
        let library: ITLibrary
        do { library = try ITLibrary(apiVersion: "1.0") } catch { throw Failure.noLibrary(error.localizedDescription) }
        return locked { $0.apply(library: library) }
    }

    /// The same counting on a copy of the log, for `--music-try`. The copy is updated; the real log isn't.
    static func tryOut(_ file: URL, recent: [RecentlyPlayed.Play], asked: Date) throws -> MusicLog {
        var log = try JSONDecoder().decode(MusicLog.self, from: Data(contentsOf: file))
        log.apply(recent: recent, asked: asked, answered: .now)
        log.apply(library: try ITLibrary(apiVersion: "1.0"))
        try JSONEncoder().encode(log).write(to: file, options: .atomic)
        return log
    }

    private mutating func apply(library: ITLibrary) {
        dropOldCredits(today: .now)
        for item in library.allMediaItems where item.mediaKind == .kindSong {
            let artist = (item.artist?.name ?? item.album.albumArtist ?? "").trimmingCharacters(in: .whitespaces)
            apply(song: item.persistentID.stringValue, count: item.playCount, lastPlayed: item.lastPlayedDate,
                  title: item.title, artist: artist, seconds: Int(item.totalTime / 1000), now: .now)
        }
        started = true
    }

    /// Counts the rise in one library song's play count. The library can catch up on days of
    /// iPhone plays at once, so they go on the day the song was last played, not on today.
    mutating func apply(song id: String, count: Int, lastPlayed: Date?, title: String, artist: String, seconds: Int, now: Date) {
        defer { playCounts[id] = count }
        guard started else {
            // No baseline yet: one play on the day each song was last played.
            if count > 0, let lastPlayed { add(day: DayKey.key(lastPlayed), plays: 1, seconds: seconds, artist: artist) }
            return
        }
        let rise = count - (playCounts[id] ?? 0)
        guard rise > 0 else { return }
        let played = min(lastPlayed ?? now, now)
        let key = Self.songKey(title: title, artist: artist)
        for _ in 0..<rise {
            // Plays from before the first recently played list are never counted from it.
            if let recentStarted, played > recentStarted {
                guard credit(key, fromLibrary: true, day: DayKey.key(played)) else { continue }
            }
            add(day: DayKey.key(played), plays: 1, seconds: seconds, artist: artist)
        }
    }

    /// Saves the log with the plays that are new in the account's recently played list.
    static func updateFromRecent(_ list: [RecentlyPlayed.Play], asked: Date, answered: Date) -> MusicLog {
        locked { $0.apply(recent: list, asked: asked, answered: answered) }
    }

    private static func locked(_ change: (inout MusicLog) -> Void) -> MusicLog {
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR, 0o644)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        var log = (try? JSONDecoder().decode(MusicLog.self, from: Data(contentsOf: url))) ?? MusicLog()
        change(&log)
        if let data = try? JSONEncoder().encode(log) { try? data.write(to: url, options: .atomic) }
        return log
    }

    mutating func apply(recent list: [RecentlyPlayed.Play], asked: Date, answered: Date) {
        // The app and the agent both ask; an answer from before the saved one is out of date.
        if let recentFetched, asked < recentFetched { return }
        guard !list.isEmpty else { return }
        dropOldCredits(today: answered)
        // The first list is only a baseline: Apple doesn't say when its songs were played.
        if let old = recent {
            guard let new = RecentlyPlayed.newPlays(in: list, since: old) else { return }
            let day = DayKey.key(answered)
            for play in new where credit(Self.songKey(title: play.title, artist: play.artist), fromLibrary: false, day: day) {
                add(day: day, plays: 1, seconds: play.seconds, artist: play.artist)
            }
        } else {
            recentStarted = answered
        }
        recent = list
        recentFetched = answered
    }

    /// Whether a play should be counted. One play can show up in both the recently played list
    /// and the library's play counts, days apart: the first to report it counts and leaves a
    /// credit, which the other uses up instead of counting it again.
    mutating func credit(_ key: String, fromLibrary: Bool, day: String) -> Bool {
        if let i = credits.firstIndex(where: { $0.key == key && $0.fromLibrary != fromLibrary }) {
            credits.remove(at: i)
            return false
        }
        credits.append(Credit(key: key, fromLibrary: fromLibrary, day: day))
        return true
    }

    /// Credits last a week, so a play heard later isn't mistaken for an old one.
    private mutating func dropOldCredits(today: Date) {
        let oldest = DayKey.key(Calendar.current.date(byAdding: .day, value: -7, to: today)!)
        credits.removeAll { $0.day < oldest }
    }

    static func songKey(title: String, artist: String) -> String {
        "\(artist)|\(title)".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    mutating func add(day: String, plays: Int, seconds length: Int, artist: String) {
        songs[day, default: 0] += plays
        seconds[day, default: 0] += plays * length
        if !artist.isEmpty { artists[day, default: []].insert(artist) }
    }
}
