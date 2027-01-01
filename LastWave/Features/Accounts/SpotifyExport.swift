import Foundation

/// One selectable playlist. Retain only the metadata needed to search for songs.
struct SpotifyExport: Sendable {
    enum Problem: LocalizedError {
        case tooLarge, unreadable, noSongs, playlistTooLarge

        var errorDescription: String? {
            switch self {
            case .tooLarge: L("Choose a Spotify JSON file no larger than 25 MiB.", "Выберите JSON-файл Spotify размером до 25 МиБ.")
            case .unreadable: L(
                "Choose an extracted Spotify Playlist1.json or YourLibrary.json file.",
                "Распакуйте архив Spotify и выберите файл Playlist1.json или YourLibrary.json."
            )
            case .noSongs: L("No songs with both an artist and a title were found.", "Нет треков, для которых указаны и исполнитель, и название.")
            case .playlistTooLarge: L("This playlist exceeds the 16 MiB import limit.", "Размер плейлиста превышает допустимые 16 МиБ.")
            }
        }
    }

    private static let limit = 25 * 1_024 * 1_024
    private typealias Object = [String: Any]
    let songs: [(artist: String, title: String)]
    let title: String
    let skipped: Int
    var count: Int { songs.count }

    static func read(_ url: URL) throws -> [Self] {
        try parse(readData(url))
    }

    static func readData(_ url: URL) throws -> Data {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let chunk = try file.read(upToCount: 256 * 1_024), !chunk.isEmpty {
            guard data.count + chunk.count <= limit else { throw Problem.tooLarge }
            data.append(chunk)
        }
        return data
    }

    static func parse(_ data: Data) throws -> [Self] {
        guard data.count <= limit else { throw Problem.tooLarge }
        let json = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? Object else { throw Problem.unreadable }
        var lists = [Self]()
        if let playlists = root["playlists"] as? [Any] {
            for case let playlist as Object in playlists {
                guard let name = clean(playlist["name"]), let items = playlist["items"] as? [Any] else { continue }
                lists.append(Self(title: name, items: items, library: false))
            }
        } else if let tracks = root["tracks"] as? [Any] {
            lists.append(Self(title: L("Spotify Liked Songs", "Любимые треки Spotify"), items: tracks, library: true))
        } else {
            throw Problem.unreadable
        }
        guard lists.contains(where: { $0.count > 0 }) else { throw Problem.noSongs }
        return lists
    }

    private init(title: String, items: [Any], library: Bool) {
        self.title = title
        songs = items.compactMap { item in
            guard let row = item as? Object else { return nil }
            let track = library ? row : (row["track"] as? Object ?? row["localTrack"] as? Object)
            guard let track,
                  let artist = Self.clean(track["artistName"] ?? track["artist"]),
                  let song = Self.clean(track["trackName"] ?? track["track"]) else { return nil }
            return (artist, song)
        }
        skipped = items.count - songs.count
    }

    private static func clean(_ field: Any?) -> String? {
        guard let string = field as? String, !string.utf8.contains(0) else { return nil }
        let cleaned = string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Keep the filename safe for local storage. The original title travels separately.
    func writeTemporaryCSV() throws -> URL {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var csv = "Artist,Title"
        for song in songs {
            csv += "\n\(quoted(song.artist)),\(quoted(song.title))"
        }
        guard csv.utf8.count <= 16 * 1_024 * 1_024 else { throw Problem.playlistTooLarge }
        let safe = title.replacingOccurrences(of: "/", with: "∕").replacingOccurrences(of: ":", with: "꞉")
        var name = ""
        for letter in safe {
            guard name.utf8.count + letter.utf8.count <= 200 else { break }
            name.append(letter)
        }
        if name.isEmpty || name == "." || name == ".." { name = "Spotify Playlist" }
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent(name + ".csv")
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            try Data(csv.utf8).write(to: file, options: .atomic)
            return file
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }
}
