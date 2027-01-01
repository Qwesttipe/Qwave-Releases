import Foundation

/// A list of names, never the artists inferred from liked songs or playlists.
enum ArtistImport {
    enum Problem: Error { case noArtists, tooMany }

    static func read(_ file: URL) throws -> [String] {
        try parse(SpotifyExport.readData(file))
    }

    static func parse(_ data: Data) throws -> [String] {
        let json = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        let object = try JSONSerialization.jsonObject(with: json) as? [String: Any]
        guard let rows = object?["artists"] as? [Any] else { throw Problem.noArtists }
        var seen = Set<String>()
        var names = [String]()
        for row in rows {
            let item = row as? [String: Any]
            guard let raw = (row as? String) ?? (item?["name"] as? String) ?? (item?["artist"] as? String),
                  !raw.utf8.contains(0), raw.utf8.count <= 1024 else { continue }
            let name = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            guard names.count < 2_000 else { throw Problem.tooMany }
            names.append(name)
        }
        guard !names.isEmpty else { throw Problem.noArtists }
        return names
    }

    struct Match: Identifiable, Sendable {
        let name: String
        let options: [ArtistSummary]
        var selectedID: String?
        var id: String { name }
        var choice: ArtistSummary? { options.first { $0.id == selectedID } }

        init(name: String, page: SearchResults) {
            self.name = name
            var candidates = page.artists
            if case .artist(let card) = page.topResult { candidates.insert(card, at: 0) }
            var seen = Set<String>()
            options = candidates.filter { !$0.id.isEmpty && !$0.name.isEmpty && seen.insert($0.id).inserted }
            let matches = options.filter { SongMatcher.artistEquivalent(name, $0.name, preserveSymbols: true) }
            selectedID = matches.count == 1 ? matches.first?.id : nil
        }
    }

    /// Check saved channels again at confirmation time. Keep Spotify order.
    static func additions(_ rows: [Match], saved: [ArtistSummary]) -> [ArtistSummary] {
        var ids = Set(saved.map(\.id))
        return rows.compactMap(\.choice).filter { ids.insert($0.id).inserted }
    }
}
