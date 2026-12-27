// Checks Apple Music counting. Run with Tools/test_music.sh; touches no real data.
import Foundation

var failures = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failures += 1 } }
func list(_ ids: String) -> [RecentlyPlayed.Play] { ids.map { .init(id: "\($0)", title: "Song \($0)", artist: "Artist", seconds: 200) } }
func new(_ n: String, _ o: String) -> String? { RecentlyPlayed.newPlays(in: list(n), since: list(o)).map { $0.map(\.id).joined() } }

check("nothing new", new("EDCBA", "EDCBA") == "")
check("two new songs", new("GFEDCBA", "EDCBA") == "GF")
check("new songs push old ones off the end", new("GFEDC", "EDCBA") == "GF")
check("repeat listed twice", new("EEDCBA", "EDCBA") == "E")
check("repeat listed twice, full list", new("AEDCB", "EDCBA") == "A")
check("older song moved to the top", new("CEDBA", "EDCBA") == "C")
check("moved to the top plus a new song", new("FCEDBA", "EDCBA") == "FC")
check("older copy of the list", new("CBAZY", "EDCBA") == nil)
check("everything scrolled past", new("VWXYZ", "EDCBA") == "VWXYZ")
check("short lists", new("BA", "A") == "B")

let t0 = Date(timeIntervalSince1970: 1_798_300_000), day = DayKey.key(t0)
func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
var log = MusicLog()
log.apply(recent: list("CBA"), asked: t0, answered: at(1))
check("first list is only a baseline", log.songs.isEmpty)
log.apply(recent: list("EDCBA"), asked: at(600), answered: at(601))
check("two plays counted, with their time", log.songs[day] == 2 && log.seconds[day] == 400)
log.apply(recent: list("EDCBA"), asked: at(600), answered: at(602))
check("same list from the other process counts once", log.songs[day] == 2)
log.apply(recent: list("FEDCBA"), asked: at(590), answered: at(603))
check("answer asked for before the saved one is ignored", log.songs[day] == 2)
log.apply(recent: [], asked: at(700), answered: at(701))
check("empty answer keeps the list", log.recent?.count == 5)

let e = MusicLog.songKey(title: "song e", artist: "ARTIST")
check("library report of a streamed play isn't counted again", !log.credit(e, fromLibrary: true, day: day))
check("a second library play of it is", log.credit(e, fromLibrary: true, day: day))
check("the list catching up on that one isn't", !log.credit(e, fromLibrary: false, day: day))

var lib = MusicLog(); lib.started = true; lib.playCounts = ["1": 1]
let earlier = at(-4 * 86400), later = at(1200)
func song(_ count: Int, _ played: Date?) { lib.apply(song: "1", count: count, lastPlayed: played, title: "Song A", artist: "Artist", seconds: 200, now: later) }
lib.apply(recent: list("ABC"), asked: t0, answered: at(1))
song(3, earlier)
check("library catching up counts on the day played, not today", lib.songs == [DayKey.key(earlier): 2])
check("and leaves no credit, since the first list had it", lib.credits.isEmpty)
lib.apply(recent: list("ABC"), asked: at(600), answered: at(601))
lib.apply(recent: list("BAC"), asked: at(700), answered: at(701))
lib.apply(recent: list("ABC"), asked: at(800), answered: at(801))
check("new plays after that count", lib.songs[day] == 2)
song(5, at(900))
check("played twice in a row: the library adds the one the list can't show", lib.songs[day] == 3)
song(5, at(900))
check("reading the library again adds nothing", lib.songs[day] == 3)

let old = #"{"seconds":{"2026-10-18":10},"songs":{"2026-10-18":1},"artists":{"2026-10-18":["X"]},"playCounts":{"1":2},"started":true}"#
let loaded = try? JSONDecoder().decode(MusicLog.self, from: Data(old.utf8))
check("a 1.1.5 file keeps its history", loaded?.songs == ["2026-10-18": 1] && loaded?.started == true && loaded?.recent == nil)
let again = try? JSONDecoder().decode(MusicLog.self, from: JSONEncoder().encode(log))
check("saves and loads", again?.recent == log.recent && again?.credits == log.credits && again?.recentStarted == log.recentStarted && again?.songs == log.songs)

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
