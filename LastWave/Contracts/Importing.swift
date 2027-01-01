import Foundation

/// One song of a playlist from somewhere else, before it is found on YouTube Music.
struct ImportedRow: Codable, Hashable, Sendable {
    var title: String
    var artist: String
    var album: String?
    var duration: TimeInterval?
    /// Known when the list came from YouTube.
    var videoID: String?
}

enum ImportFailure: String, Error, Codable, Hashable, Sendable {
    case network, empty, mismatch
}

struct ImportIssue: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var row: ImportedRow
    var reason: ImportFailure
}

struct ImportedList: Equatable, Sendable {
    var title: String
    var rows: [ImportedRow]
    /// Songs that need no search.
    var tracks: [Track] = []
    /// The source shows strangers only the first songs.
    var isCutShort = false
}

enum ImportSource: Hashable, Sendable {
    /// Any text a person might paste.
    case link(String)
    case file(URL)
    case spotifyCSV(URL, title: String)
    case playlist(MusicService, id: String, title: String)
    case likedSongs(MusicService)
}

struct ImportResult: Hashable, Sendable {
    var title: String
    var found: Int
    var missing: [ImportIssue]
    var isCutShort: Bool
    /// Nil when the songs went to Liked Songs.
    var playlistID: UserPlaylist.ID?
    var isRepair = false

    var target: ImportTarget { playlistID.map(ImportTarget.playlist) ?? .likes }
}

enum ImportTarget: Hashable, Sendable, Identifiable {
    case playlist(UserPlaylist.ID)
    case likes
    var id: Self { self }
}

enum ImportState: Hashable, Sendable {
    case idle
    case reading
    case destination(String)
    case matching(title: String, done: Int, total: Int, retry: Bool = false)
    case finished(ImportResult)
    case failed(String)

    var isRunning: Bool {
        switch self {
        case .reading, .destination, .matching: true
        case .idle, .finished, .failed: false
        }
    }
}

/// Implemented by `PlaylistImporter`. One import runs at a time and goes on when its screen is closed.
@MainActor
protocol PlaylistImporting: AnyObject, Observable {
    var state: ImportState { get }
    var repairing: ImportTarget? { get }
    func start(_ source: ImportSource)
    /// Nil explicitly requests a separate copy.
    func selectDestination(_ id: UserPlaylist.ID?)
    func retry(_ target: ImportTarget, original: [ImportedRow]?)
    func choose(_ track: Track, for issue: ImportIssue, in target: ImportTarget) -> Bool
    /// Stops a running import without saving anything, or puts away the last result.
    func reset()
}

/// Everything the user made in the app. Logins and addon addresses are never part of it.
struct LibraryBackup: Codable, Sendable {
    var version = 1
    var createdAt = Date.now
    var liked: [Track] = []
    var playlists: [UserPlaylist] = []
    var savedAlbums: [AlbumSummary] = []
    var savedArtists: [ArtistSummary] = []
    var history: [HistoryEntry] = []
    var likedImportIssues: [ImportIssue]?
}
