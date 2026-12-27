import AppKit
import Observation

/// Apple Music: minutes listened, songs played and different artists heard, per day, from
/// two places:
///
/// - The account's recently played list (RecentlyPlayed.swift): songs streamed on any device.
///   It has no play times, so a play counts on the day HabitLens first sees it.
/// - This Mac's Music library, which keeps a play count per song: covers the person's own
///   files. Each rise counts on the day the song was last played. Before the first look there's no
///   baseline: each song's last played day counts as one play, so earlier days are a floor.
///
/// A play that shows up in both counts once (MusicLog.credit). The app and the background
/// agent can both run; everything lives in one file, read and written under a lock.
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
        Diagnostics.note("Apple Music: counting")
        counting = true
        defer { counting = false }
        var problems: [String] = []
        var log: MusicLog?
        do {
            let asked = Date.now
            let plays = try await RecentlyPlayed.fetch()
            let answered = Date.now
            log = await Task.detached(priority: .utility) { MusicLog.updateFromRecent(plays, asked: asked, answered: answered) }.value
            Diagnostics.note("Apple Music: \(plays.count) recently played songs")
        } catch {
            problems.append(RecentlyPlayed.advice(for: error)
                ?? "Couldn't get your recently played songs from Apple Music (\(error.localizedDescription)). Only plays in this Mac's Music library count for now.")
            Diagnostics.note("Apple Music recently played: \(error)")
        }
        switch await Task.detached(priority: .utility, operation: { Result { try MusicLog.updateFromLibrary() } }).value {
        case .success(let updated): log = updated
        case .failure(let failure):
            problems.append(failure.localizedDescription)
            Diagnostics.note("Apple Music: \(failure.localizedDescription)")
        }
        error = problems.isEmpty ? nil : problems.joined(separator: "\n")
        guard let log else { return }
        let today = DayKey.key(.now)
        minutesToday = (log.seconds[today] ?? 0) / 60
        songsToday = log.songs[today] ?? 0
        artistsToday = log.artists[today]?.count ?? 0
        daysOfHistory = log.songs.count
        await MeasuredApps.shared.publish(.musicMinutes, days: log.seconds.mapValues { $0 / 60 })
        await MeasuredApps.shared.publish(.musicSongs, days: log.songs)
        await MeasuredApps.shared.publish(.musicArtists, days: log.artists.mapValues { $0.count })
    }
}
