import Foundation
import Testing
@testable import PistaSolKit

// Opt-in check of a real city pack: every club is found by its names, their words and their initials.
// Run with PS_REAL_PACK=<path to build/<city>>; skipped otherwise.
@Test(.enabled(if: ProcessInfo.processInfo.environment["PS_REAL_PACK"] != nil))
func everyClubIsFoundByTheWaysPeopleTypeIt() throws {
    let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PS_REAL_PACK"]!)
    let pack = try CityPack(directory: dir)
    let clubs = try pack.clubs(), courts = try pack.courts()
    let filler: Set<String> = ["de", "del", "la", "el", "les", "els", "los", "las", "i", "y", "d", "l", "a"]
    func plain(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        t.removeAll { "'’`·.".contains($0) }   // as the search does: "Let's" is one word, "Col·legi" too
        return t
    }
    var failures: [String] = []
    var checked = 0
    for club in clubs {
        for name in [club.name].compactMap({ $0 }) + club.aliases {
            let ws = plain(name).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            let content = ws.filter { !filler.contains($0) && $0.first?.isLetter == true }
            var queries = [name, plain(name)]
            queries += ws.filter { $0.count >= 4 }
            if content.count >= 3 {   // "CN Montjuïc", "CEM Maresme": initials of all but the last word, then it
                queries.append(content.dropLast().compactMap(\.first).map(String.init).joined() + " " + content.last!)
            }
            for q in queries {
                checked += 1
                let hits = searchClubsAndCourts(q, clubs: clubs, courts: courts)
                if !hits.contains(where: { $0.clubID == club.id }) { failures.append("\(club.id) «\(name)»: \(q)") }
            }
        }
    }
    print("checked \(checked) queries for \(clubs.count) clubs; \(failures.count) failed")
    for f in failures { print("  MISS", f) }
    #expect(failures.isEmpty)
}
