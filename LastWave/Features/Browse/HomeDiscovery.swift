import Foundation

/// A snapshot so the queue and row indices stay in sync as plays enter history.
struct ArtistMix: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let tracks: [Track]
}

/// Artist cards represent subscriptions. Other library music still contributes to mixes.
struct HomeDiscovery {
    let artists: [ArtistSummary]
    let mixes: [ArtistMix]

    init(saved: [ArtistSummary] = [], liked: [Track] = [], recent: [Track] = [],
         playlists: [[Track]] = [], albums: [AlbumSummary] = []) {
        var cards = Array(saved.prefix(12))
        // Older subscriptions sometimes lack a portrait. Borrow artwork only for a matching ID.
        var missing = Set(cards.filter { $0.artworkURL == nil }.map(\.id))
        func fillArtwork(_ credits: [ArtistRef], from artwork: URL?) {
            guard !missing.isEmpty, let artwork else { return }
            for credit in credits {
                if let id = credit.id, missing.remove(id) != nil, let index = cards.firstIndex(where: { $0.id == id }) {
                    cards[index].artworkURL = artwork
                }
            }
        }
        var groups: [String: Group] = [:]
        var seen = Set<Track.ID>()

        func add(_ track: Track, weight: Int) {
            guard track.podcast == nil, !track.id.isEmpty, let lead = track.artists.first,
                  let key = Self.key(lead), seen.insert(track.id).inserted else { return }
            fillArtwork(track.artists, from: track.artworkURL)
            if groups[key] == nil { groups[key] = Group(name: lead.name, order: groups.count) }
            groups[key]?.score += weight
            groups[key]?.songs.append(track)
        }

        // The library supplies newest first. Bound the work even after importing large playlists.
        for song in liked.prefix(200) { add(song, weight: 3) }
        for song in recent.prefix(120) { add(song, weight: 2) }
        for song in playlists.prefix(12).joined().prefix(512) { add(song, weight: 1) }
        for album in albums.prefix(12) { fillArtwork(album.artists, from: album.artworkURL) }
        artists = cards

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
}
