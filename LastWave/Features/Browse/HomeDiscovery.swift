import Foundation

/// A snapshot so the queue and row indices stay in sync as plays enter history.
struct ArtistMix: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let tracks: [Track]
}

/// Only uses library snapshots. The catalogue can supply artist links on first launch,
/// but it never contributes to a personal mix.
struct HomeDiscovery {
    let artists: [ArtistSummary]
    let mixes: [ArtistMix]

    init(saved: [ArtistSummary] = [], liked: [Track] = [], recent: [Track] = [],
         playlists: [[Track]] = [], albums: [AlbumSummary] = []) {
        var cards = ArtistCards()
        for artist in saved.prefix(12) { cards.add(artist) }
        var groups: [String: Group] = [:]
        var seen = Set<Track.ID>()

        func add(_ track: Track, weight: Int) {
            guard track.podcast == nil, !track.id.isEmpty, let lead = track.artists.first,
                  let key = Self.key(lead), seen.insert(track.id).inserted else { return }
            cards.add(track.artists, artwork: track.artworkURL)
            if groups[key] == nil { groups[key] = Group(name: lead.name, order: groups.count) }
            groups[key]?.score += weight
            groups[key]?.songs.append(track)
        }

        // The library supplies newest first. Bound the work even after importing large playlists.
        for song in liked.prefix(200) { add(song, weight: 3) }
        for song in recent.prefix(120) { add(song, weight: 2) }
        for song in playlists.prefix(12).joined().prefix(512) { add(song, weight: 1) }
        for album in albums.prefix(12) { cards.add(album.artists, artwork: album.artworkURL) }
        artists = cards.items

        let ranked = groups.filter { $0.value.songs.count >= 2 }.sorted {
            let a = $0.value, b = $1.value
            return a.score == b.score ? a.order < b.order : a.score > b.score
        }
        // Adjoining songs in a personal playlist provide a weak second signal.
        // Keep only transitions between different credited artists, bounded by the same budget.
        var neighbors: [String: [Track]] = [:]
        var budget = 512
        for playlist in playlists.prefix(12) {
            if budget == 0 { break }
            var previous: String?
            for track in playlist.prefix(budget) {
                budget -= 1
                guard track.podcast == nil, !track.id.isEmpty,
                      let lead = track.artists.first, let id = Self.key(lead) else { continue }
                if let previous, id != previous { neighbors[previous, default: []].append(track) }
                previous = id
            }
        }
        var result: [ArtistMix] = []
        for (key, group) in ranked {
            // A joint credit is evidence of a connection. Add at most one familiar
            // track from each guest. Fill remaining slots from the same playlist.
            var guests: [Track] = []
            var used: Set<String> = [key]
            for track in group.songs.prefix(20) {
                for artist in track.artists.dropFirst() {
                    if let id = Self.key(artist), used.insert(id).inserted, let guest = groups[id]?.songs.first {
                        guests.append(guest)
                    }
                }
            }
            for neighbor in neighbors[key] ?? [] {
                if let lead = neighbor.artists.first, let id = Self.key(lead), used.insert(id).inserted {
                    guests.append(neighbor)
                }
            }
            var songs: [Track] = []
            var songIDs = Set<Track.ID>()
            for (index, track) in group.songs.prefix(20).enumerated() {
                if songIDs.insert(track.id).inserted { songs.append(track) }
                if index < guests.count, songIDs.insert(guests[index].id).inserted { songs.append(guests[index]) }
                if songs.count >= 20 { break }
            }
            guard songs.count >= 3 else { continue }
            result.append(ArtistMix(id: key, name: group.name, tracks: Array(songs.prefix(20))))
            if result.count == 4 { break }
        }
        mixes = result
    }

    static func catalogArtists(in shelves: [Shelf]) -> [ArtistSummary] {
        var cards = ArtistCards()
        for item in shelves.lazy.flatMap(\.items).prefix(120) {
            switch item {
            case .artist(let artist): cards.add(artist)
            case .track(let track) where track.podcast == nil: cards.add(track.artists, artwork: track.artworkURL)
            case .album(let album): cards.add(album.artists, artwork: album.artworkURL)
            default: break
            }
            if cards.items.count == 12 { break }
        }
        return cards.items
    }

    private struct Group {
        let name: String
        let order: Int
        var score = 0
        var songs: [Track] = []
    }

    /// Name-only credits can form a mix but never a link to a made-up artist ID.
    private static func key(_ artist: ArtistRef) -> String? {
        let name = artist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let id = artist.id, !id.isEmpty { return "id:\(id)" }
        return "name:\(name.lowercased())"
    }

    private struct ArtistCards {
        var items: [ArtistSummary] = []

        mutating func add(_ artist: ArtistSummary) {
            guard !artist.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !artist.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if let index = items.firstIndex(where: { $0.id == artist.id }) {
                if items[index].artworkURL == nil { items[index].artworkURL = artist.artworkURL }
            } else if items.count < 12 {
                items.append(artist)
            }
        }

        mutating func add(_ credits: [ArtistRef], artwork: URL?) {
            guard items.count < 12 || items.contains(where: { $0.artworkURL == nil }) else { return }
            for credit in credits {
                if let id = credit.id { add(ArtistSummary(id: id, name: credit.name, artworkURL: artwork)) }
            }
        }
    }
}
