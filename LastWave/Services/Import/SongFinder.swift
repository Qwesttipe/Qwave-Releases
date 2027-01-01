import Foundation

/// Finds a song from somewhere else on YouTube Music.
struct SongFinder: Sendable {
    let catalog: any MusicCatalog

    func find(_ row: ImportedRow) async throws -> Track? {
        let result = try await search(row, previous: nil)
        if case .success(let track) = result { return track }
        if case .success(let track) = try await search(row, previous: result) { return track }
        return nil
    }

    /// Transport errors stop a row immediately. The batch decides when to try it again.
    func search(_ row: ImportedRow, previous: Result<Track, ImportFailure>?) async throws -> Result<Track, ImportFailure> {
        try Task.checkCancellation()
        let restart = previous == nil || previous == .failure(.network)
        if let id = row.videoID, restart || row.title.isEmpty {
            let track = try await catalog.track(id: id)
            try Task.checkCancellation()
            if let track, track.id == id { return .success(track) }
        }
        guard !row.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.empty) }
        let wanted = ImportCandidate.readings(of: SongIdentity(row))
        let queries = SongMatcher.queries(for: wanted[0].song)
        guard let primary = queries.first else { return .failure(.empty) }
        var requests: [(String, SearchScope)] = []
        if restart {
            requests = queries.prefix(2).map { ($0, .songs) }
        }
        if previous != nil {
            // On a miss, also try the spelling used by the local catalogue.
            let original = wanted[0].song
            if (original.title + original.artist).range(of: "[А-Яа-яЁё]", options: .regularExpression) != nil,
               let artist = SongMatcher.alternativeArtist(original.artist) {
                requests.append(("\(original.title) \(artist)", .songs))
            }
            // Use one existing retry slot for files with reversed columns.
            let reversed = wanted.dropFirst().first.flatMap { SongMatcher.queries(for: $0.song).first }
            if let alternate = reversed ?? queries.dropFirst(2).first,
               !queries.prefix(2).contains(where: { $0.lowercased() == alternate.lowercased() }) {
                requests.append((alternate, .songs))
            }
            requests += [(primary, .all), (primary, .videos)]
        }
        var hadCandidates = previous == .failure(.mismatch)
        for (query, scope) in requests {
            try Task.checkCancellation()
            let page = try await catalog.search(query, scope: scope)
            try Task.checkCancellation()
            // Reserve room for the card and videos even on a long songs page.
            var candidates = Array(page.tracks.prefix(20))
            if case .track(let track)? = page.topResult { candidates.append(track) }
            candidates += page.videos.prefix(10)
            hadCandidates = hadCandidates || !candidates.isEmpty
            if let track = Self.best(candidates, for: wanted) { return .success(track) }
        }
        return .failure(hadCandidates ? .mismatch : .empty)
    }

    static func best(_ found: [Track], for row: ImportedRow) -> Track? {
        best(found, for: ImportCandidate.readings(of: SongIdentity(row)))
    }

    private static func best(_ found: [Track], for wanted: [ImportCandidate]) -> Track? {
        var best: (track: Track, rank: (Int, Int))?
        for track in found.prefix(31) where !track.id.isEmpty && track.podcast == nil {
            let readings = ImportCandidate.readings(of: SongIdentity(track))
            for target in wanted {
                for hit in readings {
                    guard let score = target.score(hit, existing: false) else { continue }
                    // A normal interpretation takes precedence over guessing which field was reversed.
                    let rank = (target.mode == .direct && hit.mode == .direct ? 1 : 0, score)
                    if let best, best.rank >= rank { continue }
                    best = (track, rank)
                }
            }
        }
        return best?.track
    }

    /// A title alone is insufficient to silently discard a row from an old export.
    static func matchesExisting(_ track: Track, row: ImportedRow) -> Bool {
        if let id = row.videoID { return !id.isEmpty && track.id == id }
        guard track.podcast == nil else { return false }
        let found = ImportCandidate.readings(of: SongIdentity(track))
        return ImportCandidate.readings(of: SongIdentity(row)).contains { target in
            found.contains { target.score($0, existing: true) != nil }
        }
    }

    static func unmatched(_ rows: [ImportedRow], in tracks: [Track]) -> [ImportedRow] {
        guard !tracks.isEmpty else { return rows }
        let ids = Set(tracks.map(\.id))
        let songs = tracks.filter { $0.podcast == nil }.flatMap { ImportCandidate.readings(of: SongIdentity($0)) }
        let byTitle = Dictionary(grouping: songs, by: \.titleKey)
        return rows.filter { row in
            if let id = row.videoID { return id.isEmpty || !ids.contains(id) }
            return !ImportCandidate.readings(of: SongIdentity(row)).contains { target in
                (byTitle[target.titleKey] ?? []).contains { target.score($0, existing: true) != nil }
            }
        }
    }
}

private extension SongIdentity {
    init(_ row: ImportedRow) {
        self.init(title: row.title, artist: row.artist, album: row.album ?? "", duration: row.duration ?? 0)
    }
}

/// Search, scoring and local recovery must agree on how to read the same metadata.
private struct ImportCandidate: Sendable {
    enum Mode: Sendable { case direct, embedded, reversed }
    let song: SongIdentity
    let mode: Mode
    let titleKey: String

    private init(_ song: SongIdentity, mode: Mode) {
        self.song = song
        self.mode = mode
        titleKey = SongMatcher.parse(song.title, artist: song.artist, album: song.album).core
    }

    // A hyphen inside a word (Где-то) never separates fields.
    private static let separator = TextPattern(#"\s+[-–—]\s+|\s*[–—]\s*"#)

    static func readings(of source: SongIdentity) -> [Self] {
        var song = source
        song.artist = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let embedded = song.artist.isEmpty
        if embedded, let dash = separator.firstMatch(in: source.title) {
            song.artist = String(source.title[..<dash.range.lowerBound])
            song.title = String(source.title[dash.range.upperBound...])
        }
        guard !song.artist.isEmpty, !song.title.isEmpty else { return [Self(source, mode: .direct)] }
        var swapped = song
        swapped.title = song.artist
        swapped.artist = song.title
        return [Self(song, mode: embedded ? .embedded : .direct), Self(swapped, mode: .reversed)]
    }

    func score(_ hit: Self, existing: Bool) -> Int? {
        guard mode != .reversed || hit.mode != .reversed else { return nil }
        var wanted = song
        if wanted.artist.isEmpty {
            guard !existing, hit.mode == .direct, titleKey == hit.titleKey else { return nil }
            wanted.artist = hit.song.artist
        }
        let strict = mode != .direct || hit.mode != .direct
        if strict || existing {
            guard titleKey == hit.titleKey,
                  SongMatcher.hasRequestedArtists(wanted.artist, in: hit.song.artist, exactly: strict) else { return nil }
            if wanted.duration > 0, hit.song.duration > 0, abs(wanted.duration - hit.song.duration) > 5 { return nil }
        }
        return SongMatcher.score(hit.song, for: wanted, importing: true)
    }
}
