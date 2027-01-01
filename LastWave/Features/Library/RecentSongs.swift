import Foundation

/// History is newest first. Count songs after skipping repeated plays and podcast episodes.
func mostRecentSongs(in history: some Sequence<Track>) -> [Track] {
    var seen = Set<Track.ID>()
    var tracks: [Track] = []
    for track in history where track.podcast == nil && !track.id.isEmpty {
        guard seen.insert(track.id).inserted else { continue }
        tracks.append(track)
        if tracks.count == 20 { break }
    }
    return tracks
}
