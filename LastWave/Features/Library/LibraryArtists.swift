import Foundation

/// A read-only directory. A playlist credit must never create a subscription or a saved artist.
struct LibraryArtists: Equatable, Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        var catalogID: String?
        var name: String
        var artworkURL: URL?
        var id: String { catalogID.map { "catalog:" + $0 } ?? "name:" + name.lowercased() }

        var artist: ArtistSummary? {
            guard let catalogID else { return nil }
            return ArtistSummary(id: catalogID, name: name, artworkURL: artworkURL)
        }
    }

    let saved: [ArtistSummary]
    let others: [Entry]
    var count: Int { saved.count + others.count }

    init(saved: [ArtistSummary] = [], liked: [Track] = [], playlists: [[Track]] = [], albums: [AlbumSummary] = []) {
        var seen = Set<String>()
        self.saved = saved.filter { seen.insert($0.id).inserted }
        var names = Set(self.saved.map { Self.normalized($0.name) })
        var artists: [String: Entry] = [:]
        var unidentified: [String: Entry] = [:]

        func include(_ credits: [ArtistRef], cover: URL?, hasTrack: Bool) {
            for credit in credits {
                let name = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let key = name.lowercased()
                guard let id = credit.id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                    if hasTrack, !names.contains(key), unidentified[key]?.artworkURL == nil {
                        unidentified[key] = Entry(catalogID: nil, name: name, artworkURL: cover)
                    }
                    continue
                }
                guard !seen.contains(id) else { continue }
                names.insert(key)
                if artists[id] == nil {
                    artists[id] = Entry(catalogID: id, name: name, artworkURL: cover)
                } else if artists[id]?.artworkURL == nil {
                    artists[id]?.artworkURL = cover
                }
            }
        }

        for track in liked where track.podcast == nil {
            include(track.artists, cover: track.artworkURL, hasTrack: true)
        }
        for playlist in playlists {
            for track in playlist where track.podcast == nil {
                include(track.artists, cover: track.artworkURL, hasTrack: true)
            }
        }
        for album in albums { include(album.artists, cover: album.artworkURL, hasTrack: false) }
        let local = unidentified.compactMap { names.contains($0.key) ? nil : $0.value }
        others = (Array(artists.values) + local).sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }

    /// Some old imports have an artist name but no browse ID. Show their playable rows locally.
    static func songs(named name: String, liked: [Track], playlists: [[Track]]) -> [Track] {
        let key = normalized(name)
        var seen = Set<Track.ID>()
        var songs: [Track] = []
        for list in [liked] + playlists {
            for track in list where track.podcast == nil {
                if track.artists.contains(where: { normalized($0.name) == key }), seen.insert(track.id).inserted {
                    songs.append(track)
                }
            }
        }
        return songs
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
