"""Run the actual import search against a deterministic, offline Swift catalogue."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1] / "LastWave"
IMPORT = ROOT / "Services/Import"
YOUTUBE = ROOT / "Services/YouTube"


class ImportRecoveryTests(unittest.TestCase):
    def test_search_and_retry(self):
        batch = IMPORT / "ImportBatch.swift"
        self.assertTrue(batch.is_file(), "Missing the batch search used by PlaylistImporter")
        if not shutil.which("swiftc"):
            self.skipTest("Requires a Swift 6 toolchain")
        with tempfile.TemporaryDirectory() as directory:
            fixture = pathlib.Path(directory) / "Recovery.swift"
            models = (ROOT / "Contracts/Importing.swift").read_text(encoding="utf-8")
            # Only the row and failure contracts are needed here, before the store protocols.
            fixture.write_text(models.split("struct ImportedList", 1)[0] + HARNESS, encoding="utf-8")
            binary = pathlib.Path(directory) / "recovery"
            subprocess.run([
                "swiftc", "-swift-version", "6", "-parse-as-library",
                str(ROOT / "Contracts/Catalog.swift"), str(ROOT / "Services/Storage/TextPattern.swift"),
                str(YOUTUBE / "YouTubeCatalog.swift"), str(YOUTUBE / "MusicParser.swift"),
                str(YOUTUBE / "JSONNode.swift"),
                str(IMPORT / "SongMatcher.swift"), str(IMPORT / "SongFinder.swift"),
                str(batch), str(fixture), "-o", str(binary),
            ], check=True)
            subprocess.run([str(binary)], check=True, timeout=30)


HARNESS = r'''
// Exercise the real YouTube search parser with a local transport.
struct YouTubeSession: Sendable {}
struct SessionBox: Sendable { var current: YouTubeSession? }
enum YouTubeLibrary { static let likedID = "LL" }
enum LastWaveError: Error { case http(status: Int), notFound(String), badResponse(String) }
struct InnerTube: Sendable {
    typealias Fields = [String: any Sendable]
    static let shared = InnerTube(body: "")
    let body: String
    func post(_ endpoint: String, _ fields: Fields, session: YouTubeSession?, namesDays: Bool,
              attempts: Int) async throws -> Data { Data(body.utf8) }
    func forgetVisitor() async {}
}

func song(_ id: String, _ title: String, _ artist: String = "Band") -> Track {
    Track(id: id, title: title, artists: [ArtistRef(name: artist)])
}

actor Catalogue: MusicCatalog {
    var calls: [String: Int] = [:]
    var active = 0
    var peak = 0
    var failureTime: ContinuousClock.Instant?

    func search(_ query: String, scope: SearchScope) async throws -> SearchResults {
        let name = String(query.lowercased().split(separator: " ").first!)
        calls[name, default: 0] += 1
        active += 1
        peak = max(active, peak)
        defer { active -= 1 }
        try await Task.sleep(for: .milliseconds(name == "first" ? 80 : 5))
        let match = song(name, name)
        switch name {
        case "retry":
            if let failureTime {
                precondition(failureTime.duration(to: .now) >= .milliseconds(100))
            } else {
                failureTime = .now
                throw URLError(.timedOut)
            }
        case "offline": throw URLError(.notConnectedToInternet)
        case "empty", "band": return SearchResults()
        case "lum", "лум", "снегопад":
            if query.lowercased() == "снегопад lum", scope == .songs {
                return SearchResults(tracks: [song("snow", "Снегопад", "Лум")])
            }
            return SearchResults(topResult: .track(song("other", "Снегопад", "Лумм")))
        case "солнцепад":
            if query.lowercased() == "солнцепад лум" && scope == .songs {
                return SearchResults(tracks: [song("summer","Солнцепад","Лум")])
            }
            return SearchResults()
        case "wrong":
            return scope == .songs ? SearchResults(tracks: [song("cover", "wrong (кавер)")]) : SearchResults()
        case "top":
            let unrelated = Array(repeating: song("other", "Other"), count: 40)
            return scope == .all ? SearchResults(topResult: .track(match), tracks: unrelated) : SearchResults()
        case "video": return scope == .videos ? SearchResults(videos: [match]) : SearchResults()
        case "wait": try await Task.sleep(for: .seconds(15))
        default: break
        }
        return SearchResults(tracks: [match])
    }

    func track(id: String) async throws -> Track? { song(id, "By ID") }
    func home(continuation: String?) async throws -> HomePage { fatalError() }
    func suggestions(for query: String) async throws -> [String] { fatalError() }
    func album(id: String) async throws -> AlbumDetail { fatalError() }
    func artist(id: String) async throws -> ArtistDetail { fatalError() }
    func playlist(id: String) async throws -> PlaylistDetail { fatalError() }
    func radio(for track: Track) async throws -> [Track] { fatalError() }
}

@MainActor final class ProgressLog {
    var steps: [(Int, Int, Bool)] = []
}

@main struct Recovery {
    static func checkResponses() async throws {
        let empty = #"{"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[]}}}}]}}}"#
        let result = try await YouTubeCatalog(tube: InnerTube(body: empty)).search("test", scope: .songs)
        precondition(result.isEmpty)
        for invalid in ["<html>", "{}", #"{"error":{"code":429}}"#] {
            do {
                _ = try await YouTubeCatalog(tube: InnerTube(body: invalid)).search("test", scope: .songs)
                preconditionFailure("An invalid service reply was reported as no hits")
            } catch is URLError {}
        }
    }

    static func checkMatching() {
        let duet = ImportedRow(title: "Всё, ещё… (feat. Луна)", artist: "Север × Луна")
        let original = song("original", "Все еще (Official Audio)", "Луна & Север")
        let wrong = song("wrong", "Все еще", "Северный ветер")
        let differentDuet = song("guest", "Все еще", "Луна & Восток")
        let solo = song("solo", "Все еще", "Север")
        let other = ImportedRow(title: "Все еще", artist: "Другой")
        let similar = song("similar", "Все еще", "Север и Юг Records")
        let lead = ImportedRow(title: "Все еще", artist: "Север")
        let hyphen = ImportedRow(title: "Где-то", artist: "X")
        precondition(SongFinder.matchesExisting(song("x", "Где то", "X"), row: hyphen))
        precondition(!SongFinder.matchesExisting(song("x", "То", "X"), row: hyphen))
        let symbol = ImportedRow(title:"∞",artist:"Band")
        let same = song("same","∞")
        precondition(SongFinder.best([same],for:symbol) == same)
        precondition(SongFinder.unmatched([symbol],in:[same]).isEmpty)
        precondition(SongFinder.best([song("x","∆"),song("live","∞ (Live)")],for:symbol) == nil)
        let withYou = ImportedRow(title: "Run With You", artist: "Band")
        precondition(SongFinder.best([song("x", "Run")], for: withYou) == nil)
        precondition(SongFinder.best([wrong, solo, original], for: duet) == original)
        precondition(SongFinder.unmatched([duet], in: [solo]) == [duet])
        precondition(SongFinder.best([song("live", "Все еще | Live at Wembley", "Север")], for: lead) == nil)
        let separate = ImportedRow(title: "Две звезды", artist: "Север, Луна")
        let together = song("duo", "Две звезды", "Север и Луна")
        precondition(SongFinder.matchesExisting(together, row: separate))
        precondition(!SongFinder.matchesExisting(differentDuet, row: duet))
        var covers = solo
        covers.album = AlbumRef(title: "Cover Album")
        precondition(SongFinder.best([covers], for: lead) == nil)
        precondition(SongFinder.matchesExisting(original, row: duet))
        precondition(!SongFinder.matchesExisting(original, row: other))
        precondition(SongFinder.best([similar], for: lead) == nil)
        for variant in ["кавер", "ремикс", "ускоренная версия", "slowed", "sped up", "cover", "live", "DJ Remix"] {
            let alternate = song("alternate", "Все еще (\(variant))", "Север")
            precondition(SongFinder.best([alternate], for: lead) == nil, variant)
            precondition(!SongFinder.matchesExisting(alternate, row: lead), variant)
        }
        let remix = ImportedRow(title: "Все еще (DJ Remix)", artist: "Север")
        precondition(SongFinder.best([original], for: remix) == nil)
        let known = ImportedRow(title: "", artist: "", videoID: "original")
        let titleOnly = ImportedRow(title: "Все еще", artist: "")
        precondition(SongFinder.unmatched([duet, other, known, remix, titleOnly], in: [original]) == [other, remix, titleOnly])
    }

    static func checkArtistSpellings() {
        let row = ImportedRow(title: "Снегопад", artist: "LUM")
        let original = song("original", "Снегопад", "Лум")
        precondition(SongFinder.best([original], for: row) == original, "LUM and Лум should match")
        precondition(SongMatcher.artistEquivalent("L.U.M.", "лУм"))
        precondition(SongMatcher.artistEquivalent("Тирна", "TIRNA"))
        precondition(!SongMatcher.artistEquivalent("LUM", "Лум Records"))
        precondition(!SongMatcher.artistEquivalent("LUM", "Лумм"))
        precondition(!SongMatcher.artistEquivalent("...", ""))
        precondition(!SongMatcher.artistEquivalent("LUM", "LUM feat. Луна"))
        precondition(SongFinder.matchesExisting(song("x", "Снегопад", "L.U.M."), row: ImportedRow(title: "Снегопад", artist: "Лум")))
        for artist in ["Лумм", "Лум Records", "LUMM", "Другой"] {
            precondition(SongFinder.best([song("x", "Снегопад", artist)], for: row) == nil, artist)
        }
        let duo = song("duo", "Снегопад", "Тирна и Лум")
        let split = song("split", "Снегопад", "LUM, Тирна")
        let mixed = ImportedRow(title: "Снегопад", artist: "Тирна, LUM")
        let together = ImportedRow(title: "Снегопад", artist: "Тирна и Лум")
        let another = song("another", "Снегопад", "Тирна и Луна")
        precondition(SongFinder.best([original, another, duo], for: mixed) == duo)
        precondition(SongFinder.best([another, split], for: together) == split)
        precondition(SongFinder.best([another], for: mixed) == nil)
        precondition(SongFinder.best([original], for: mixed) == nil)
        var timed = original
        timed.duration = 145
        let timedDuo = ImportedRow(title: "Снегопад", artist: "Тирна, LUM", duration: 144)
        precondition(SongFinder.best([timed], for: timedDuo) == timed)
        precondition(SongFinder.unmatched([mixed, together], in: [original]) == [mixed, together])
        precondition(SongFinder.unmatched([mixed], in: [duo]).isEmpty)
        precondition(SongFinder.unmatched([together], in: [split]).isEmpty)
    }

    static func checkReversedFields() async throws {
        let original = song("snow", "Снегопад", "Лум")
        let swapped = ImportedRow(title: "LUM", artist: "Снегопад")
        let rows = [swapped, ImportedRow(title: "Лум - Снегопад", artist: ""),
                    ImportedRow(title: "Снегопад — LUM", artist: ""), ImportedRow(title: "LUM – Снегопад", artist: "")]
        for row in rows {
            precondition(SongFinder.best([original], for: row) == original)
            for other in [song("x", "Снегопад", "Другой"), song("x", "Снегопад (Live)", "Лум"),
                          song("x", "Снегопад (кавер)", "Лум"), song("x", "Снегопад (ремикс)", "Лум")] {
                precondition(SongFinder.best([other], for: row) == nil)
                precondition(!SongFinder.matchesExisting(other, row: row))
            }
        }
        precondition(SongFinder.unmatched(rows, in: [original]).isEmpty)
        let direct = song("direct", "LUM", "Снегопад")
        precondition(SongFinder.best([original, direct], for: swapped) == direct)
        let normal = ImportedRow(title: "Снегопад", artist: "LUM")
        let flippedHit = song("fields", "Лум", "Снегопад")
        let embedded = song("video", "Снегопад — Лум", "LUM")
        for track in [flippedHit, embedded] {
            precondition(SongFinder.best([track], for: normal) == track)
            precondition(SongFinder.unmatched([normal], in: [track]).isEmpty)
        }
        precondition(SongFinder.best([song("x", "Лум — Снегопад", "Чужой")], for: normal) == nil)
        let timed = ImportedRow(title: "LUM", artist: "Снегопад", duration: 144)
        var long = original
        long.duration = 210
        precondition(SongFinder.best([long], for: timed) == nil)
        let catalog = Catalogue()
        let finder = SongFinder(catalog: catalog)
        let local = try await finder.find(ImportedRow(title:"Солнцепад",artist:"LUM"))
        precondition(local?.id == "summer", "Try the artist in the other script")
        let match = try await finder.find(swapped)
        precondition(match == original, "Search must try the corrected fields after an unrelated top result")
        let retry = try await finder.search(swapped, previous: .failure(.network))
        precondition(retry == .success(original))
    }

    @MainActor static func main() async throws {
        checkMatching()
        checkArtistSpellings()
        try await checkReversedFields()
        try await checkResponses()
        let catalog = Catalogue()
        let batch = ImportBatch(catalog: catalog)
        var rows = ["first", "retry", "empty", "wrong", "top", "video", "offline"].map {
            ImportedRow(title: $0, artist: "Band")
        }
        rows.append(ImportedRow(title: "", artist: "", videoID: "known"))
        let progress = ProgressLog()
        let answers = try await batch.run(rows) { done, total, retry in
            progress.steps.append((done, total, retry))
        }
        precondition(answers == [
            .success(song("first", "first")), .success(song("retry", "retry")),
            .failure(.empty), .failure(.mismatch), .success(song("top", "top")),
            .success(song("video", "video")), .failure(.network), .success(song("known", "By ID"))
        ])
        let calls = await catalog.calls
        let peak = await catalog.peak
        precondition(calls["first"] == 1 && calls["retry"] == 2 && calls["offline"] == 2)
        precondition((2...4).contains(peak))
        precondition(progress.steps.contains { $0 == (8, 8, false) })
        precondition(progress.steps.contains { $0 == (6, 6, true) })

        let unavailable = Catalogue()
        let many = (1...200).map { ImportedRow(title: "offline \($0)", artist: "Band") }
        let skipped = try await ImportBatch(catalog: unavailable).run(many) { _, _, _ in }
        let requests = await unavailable.calls["offline"] ?? 0
        precondition(skipped.count == 200 && skipped.allSatisfy { $0 == .failure(.network) })
        precondition((2...10).contains(requests), "Must stop requesting the entire playlist while offline")

        let cancelled = Task {
            try await batch.run([ImportedRow(title: "wait", artist: "Band")]) { _, _, _ in }
        }
        while await catalog.calls["wait"] == nil { await Task.yield() }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancellation returned a partial import")
        } catch is CancellationError {}
    }
}
'''


if __name__ == "__main__":
    unittest.main()
