import Foundation
import MusicKit

/// The Apple Music account's recently played songs, newest first, from every device that
/// has Use Listening History on. Apple gives no play times and only a short list.
enum RecentlyPlayed {
    struct Play: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var artist: String
        var seconds: Int
    }

    struct AccessError: LocalizedError {
        var errorDescription: String? {
            "HabitLens isn't allowed to use Apple Music. Allow it in System Settings › Privacy & Security › Media & Apple Music."
        }
    }

    /// What the person can do about an error, when it's one they can fix.
    static func advice(for error: Error) -> String? {
        if let error = error as? AccessError { return error.localizedDescription }
        switch error as? MusicTokenRequestError {
        case .privacyAcknowledgementRequired:
            return "Open the Music app and accept its privacy notice, so HabitLens can see your recently played songs."
        case .userNotSignedIn:
            return "Sign in to your Apple Account in the Music app, so HabitLens can see your recently played songs."
        default: return nil
        }
    }

    static func fetch() async throws -> [Play] {
        guard await MusicAuthorization.request() == .authorized else { throw AccessError() }
        var plays: [Play] = []
        // Pages are capped at 30; an offset past the end answers with an empty page.
        while plays.count < 60 {
            var request = MusicRecentlyPlayedRequest<Song>()
            request.limit = 30
            request.offset = plays.count
            let page: [Song]
            do { page = Array(try await request.response().items) } catch {
                if plays.isEmpty { throw error }
                break
            }
            plays += page.map { Play(id: $0.id.rawValue, title: $0.title, artist: $0.artistName, seconds: Int($0.duration ?? 0)) }
            if page.count < 30 { break }
        }
        return plays
    }

    /// The plays in `new` that weren't in `old` (both newest first), or nil when `new` is an
    /// older copy of the list. Handles both ways a repeat can show: listed twice, or moved to
    /// the top.
    static func newPlays(in new: [Play], since old: [Play]) -> [Play]? {
        let newIDs = new.map(\.id), oldIDs = old.map(\.id)
        guard !oldIDs.isEmpty else { return new }
        for k in 0..<newIDs.count {
            let tail = newIDs[k...], added = Set(newIDs[..<k])
            if continues(tail, oldIDs) || continues(tail, oldIDs.filter { !added.contains($0) }) { return Array(new[..<k]) }
        }
        // An older copy of the list: it starts partway down the one already seen.
        if oldIDs.indices.dropFirst().contains(where: { continues(oldIDs[$0...], newIDs) }) { return nil }
        // Nothing lines up, so the songs seen before have scrolled past.
        let seen = Set(oldIDs)
        let unseen = new.filter { !seen.contains($0.id) }
        return unseen.isEmpty ? nil : unseen
    }

    /// Whether the two lists start the same, for as long as both go on. Needs three songs in
    /// common, or all there are, so one repeated song isn't taken for the old list.
    private static func continues(_ tail: ArraySlice<String>, _ old: [String]) -> Bool {
        let shared = min(tail.count, old.count)
        return shared >= min(3, old.count) && shared > 0 && tail.prefix(shared).elementsEqual(old.prefix(shared))
    }

    /// Prints each endpoint's status and the start of its answer (`--music-check --raw`).
    static func printRaw() async {
        print("authorization:", await MusicAuthorization.request())
        if let sub = try? await MusicSubscription.current { print("subscription: plays catalog \(sub.canPlayCatalogContent), cloud library \(sub.hasCloudLibraryEnabled)") }
        for path in ["catalog/us/songs/203709340", "me/storefront", "me/recent/played/tracks?limit=30", "me/recent/played/tracks", "me/recent/played/tracks?limit=10&types=songs,library-songs", "me/recent/played?limit=10", "me/history/heavy-rotation"] {
            let url = URL(string: "https://api.music.apple.com/v1/\(path)")!
            do {
                let r = try await MusicDataRequest(urlRequest: URLRequest(url: url)).response()
                print("\n\(path): \(r.urlResponse.statusCode), \(r.data.count) bytes\n\(String(decoding: r.data.prefix(500), as: UTF8.self))")
            } catch { print("\n\(path): error \(error)") }
        }
    }
}
