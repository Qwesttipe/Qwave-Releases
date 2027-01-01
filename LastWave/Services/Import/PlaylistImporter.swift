import Foundation
import Observation

@MainActor
@Observable
final class PlaylistImporter: PlaylistImporting {
    private(set) var state = ImportState.idle

    @ObservationIgnored private let catalog: any MusicCatalog
    @ObservationIgnored private let library: any LibraryStoring
    @ObservationIgnored private let accounts: any AccountManaging
    @ObservationIgnored private let pages: PublicPlaylists
    @ObservationIgnored private var work: Task<Void, Never>?

    private(set) var repairing: ImportTarget?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var previous: ImportResult?

    init(catalog: any MusicCatalog, library: any LibraryStoring, accounts: any AccountManaging, pages: PublicPlaylists = PublicPlaylists()) {
        self.catalog = catalog
        self.library = library
        self.accounts = accounts
        self.pages = pages
    }

    @ObservationIgnored private var pendingList: ImportedList?

    func start(_ source: ImportSource) {
        begin(nil) {
            let list = try await self.read(source)
            try Task.checkCancellation()
            if case .likedSongs = source { return try await self.run(list, likes: true) }
            if self.library.playlists.contains(where: { $0.hasSameName(as: list.title) }) {
                // Keep the parsed value, not the file URL. The temporary CSV may now be removed.
                self.pendingList = list
                self.state = .destination(list.title)
                return nil
            }
            return try await self.run(list)
        }
    }

    func selectDestination(_ id: UserPlaylist.ID?) {
        guard case .destination = state, let list = pendingList else { return }
        pendingList = nil
        state = .idle
        begin(id.map(ImportTarget.playlist)) {
            try await self.run(list, addingTo: id)
        }
    }

    private func begin(_ target: ImportTarget?, operation: @escaping @MainActor () async throws -> ImportResult?) {
        guard !state.isRunning else { return }
        previous = nil
        if let target, case .finished(let result) = state, result.target == target { previous = result }
        repairing = target
        generation = UUID()
        let token = generation
        state = .reading
        work = Task {
            defer {
                if generation == token { work = nil; previous = nil }
            }
            do {
                try Task.checkCancellation()
                let result = try await operation()
                if let result, !Task.isCancelled, generation == token { state = .finished(result) }
            } catch {
                if !Task.isCancelled, generation == token { state = .failed(displayError(error)) }
            }
        }
    }

    func reset() {
        generation = UUID()
        work?.cancel()
        pendingList = nil
        work = nil
        repairing = nil
        state = previous.map(ImportState.finished) ?? .idle
        previous = nil
    }

    private func run(_ list: ImportedList, likes: Bool = false, addingTo id: UserPlaylist.ID? = nil) async throws -> ImportResult {
        let rows: [ImportedRow]
        if let id {
            guard let existing = library.playlists.first(where: { $0.id == id && $0.hasSameName(as: list.title) }) else {
                throw LastWaveError.notFound(L("Playlist no longer available.", "Плейлист больше недоступен."))
            }
            rows = await Self.unmatched(list.rows, in: existing.tracks)
        } else {
            rows = list.rows
        }
        try Task.checkCancellation()
        let (found, missing) = try await match(rows, title: list.title)
        try Task.checkCancellation()
        let tracks = MusicParser.unique(list.tracks + found)
        if let id {
            guard let existing = library.playlists.first(where: { $0.id == id }) else {
                throw LastWaveError.notFound(L("Playlist no longer exists.", "Плейлист удалён."))
            }
            // Keep unresolved rows from other files. Only this import's rows supersede older results.
            var known = Set(list.rows)
            let older = (existing.importIssues ?? []).filter { known.insert($0.row).inserted }
            // The new export can credit the same recording with a different spelling.
            let keep = older.isEmpty ? Set<ImportedRow>() : Set(await Self.unmatched(older.map(\.row), in: existing.tracks + tracks))
            try Task.checkCancellation()
            guard let current = library.playlists.first(where: { $0.id == id }) else {
                throw LastWaveError.notFound(L("Playlist no longer exists.", "Плейлист удалён."))
            }
            let issues = missing + older.filter { keep.contains($0.row) }
            let count = current.tracks.count
            library.applyImport(tracks, remaining: issues, to: id, partial: list.isCutShort)
            let added = (library.playlists.first { $0.id == id }?.tracks.count ?? count) - count
            return ImportResult(title: current.displayName, found: added, missing: issues, isCutShort: list.isCutShort,
                                playlistID: id, isRepair: true)
        }
        guard !tracks.isEmpty || !missing.isEmpty else { throw LastWaveError.notFound("None of these songs could be found on YouTube Music.") }
        var result = ImportResult(title: list.title, found: tracks.count, missing: missing, isCutShort: list.isCutShort)
        if likes {
            library.merge(LibraryBackup(liked: tracks))
            // This run supersedes every row it looked up, including successes.
            var known = Set(list.rows)
            let older = library.likedImportIssues.filter { known.insert($0.row).inserted }
            result.missing = missing + older
            library.setLikedImportIssues(result.missing)
        } else {
            // Even a completely interrupted search can be resumed on the same playlist.
            let id = library.createPlaylist(named: list.title, tracks: tracks).id
            result.playlistID = id
            if !list.rows.isEmpty { library.applyImport([], remaining: missing, to: id, partial: list.isCutShort) }
        }
        return result
    }

    // MARK: Repair an existing list

    func retry(_ target: ImportTarget, original: [ImportedRow]?) {
        guard !state.isRunning else { return }
        let title: String
        let rows: [ImportedRow]
        let current: [Track]
        switch target {
        case .playlist(let id):
            guard let playlist = library.playlists.first(where: { $0.id == id }) else { return }
            title = playlist.displayName
            rows = original ?? playlist.importIssues?.map(\.row) ?? []
            current = playlist.tracks
        case .likes:
            title = L("Liked Songs", "Любимые треки")
            rows = library.likedImportIssues.map(\.row)
            current = library.liked
        }
        guard !rows.isEmpty else { return }
        begin(target) {
            let needed = await Self.unmatched(rows, in: current)
            try Task.checkCancellation()
            let (tracks, issues) = try await self.match(needed, title: title)
            try Task.checkCancellation()
            var result = ImportResult(title: title, found: 0, missing: issues, isCutShort: false, isRepair: true)
            switch target {
            case .playlist(let id):
                guard let list = self.library.playlists.first(where: { $0.id == id }) else {
                    throw LastWaveError.notFound(L("Playlist no longer exists.", "Плейлист удалён."))
                }
                result.playlistID = id
                result.title = list.displayName
                let before = list.tracks.count
                result.isCutShort = original == nil && list.importWasPartial == true
                self.library.applyImport(tracks, remaining: issues, to: id, partial: result.isCutShort)
                result.found = (self.library.playlists.first { $0.id == id }?.tracks.count ?? before) - before
            case .likes:
                let before = self.library.liked.count
                self.library.merge(LibraryBackup(liked: tracks))
                self.library.setLikedImportIssues(issues)
                result.found = self.library.liked.count - before
            }
            return result
        }
    }

    nonisolated private static func unmatched(_ rows: [ImportedRow], in tracks: [Track]) async -> [ImportedRow] {
        SongFinder.unmatched(rows, in: tracks)
    }

    func choose(_ track: Track, for issue: ImportIssue, in target: ImportTarget) -> Bool {
        guard !state.isRunning, track.podcast == nil else { return false }
        let added: Bool
        let remaining: [ImportIssue]
        switch target {
        case .playlist(let id):
            guard let list = library.playlists.first(where: { $0.id == id }),
                  let pending = list.importIssues, pending.contains(issue) else { return false }
            remaining = pending.filter { $0.id != issue.id }
            added = !list.tracks.contains { $0.id == track.id }
            library.applyImport([track], remaining: remaining, to: id, partial: nil)
        case .likes:
            guard library.likedImportIssues.contains(issue) else { return false }
            remaining = library.likedImportIssues.filter { $0.id != issue.id }
            added = !library.isLiked(track.id)
            library.setLiked(track, true)
            library.setLikedImportIssues(remaining)
        }
        if case .finished(var result) = state, result.target == target {
            result.missing = remaining
            if added { result.found += 1 }
            state = .finished(result)
        }
        return true
    }

    // MARK: Reading

    private func read(_ source: ImportSource) async throws -> ImportedList {
        switch source {
        case .link(let text):
            guard var link = PlaylistLink(text) else {
                throw LastWaveError.invalidInput("That is not a link to a playlist on Spotify, Apple Music or YouTube.")
            }
            if case .short(let url) = link {
                guard let target = try await pages.target(of: url) else { throw LastWaveError.invalidInput("That link doesn't lead to a playlist.") }
                link = target
            }
            return try await read(link)
        case .file(let url): return try await Self.read(url)
        case .spotifyCSV(let url, let title):
            var list = try await Self.read(url)
            // A playlist title can contain characters which are invalid in a file name.
            list.title = title
            return list
        case .playlist(let service, let id, _): return try await accounts.songs(of: service, playlist: id)
        case .likedSongs(let service): return try await accounts.songs(of: service, playlist: nil)
        }
    }

    private func read(_ link: PlaylistLink) async throws -> ImportedList {
        // With a login all songs can be read, and private playlists too.
        func signedIn(_ service: MusicService, _ id: String) async -> ImportedList? {
            guard accounts.account(for: service)?.isExpired == false else { return nil }
            return try? await accounts.songs(of: service, playlist: id)
        }
        switch link {
        case .youTube(let id):
            if let list = await signedIn(.youTube, id), !list.tracks.isEmpty { return list }
            let playlist = try await catalog.playlist(id: id)
            return ImportedList(title: playlist.summary.title, rows: [], tracks: playlist.tracks)
        case .spotify(let id):
            if let list = await signedIn(.spotify, id), !list.rows.isEmpty { return list }
            return try await pages.spotify(id: id)
        case .appleMusic(let url): return try await pages.appleMusic(url)
        case .short: throw LastWaveError.invalidInput("That link doesn't lead to a playlist.")
        }
    }

    /// Off the main thread; files in iCloud may have to be downloaded first.
    private nonisolated static func read(_ file: URL) async throws -> ImportedList { try PlaylistFile.read(file) }

    // MARK: Matching

    private func match(_ rows: [ImportedRow], title: String) async throws -> ([Track], [ImportIssue]) {
        guard !rows.isEmpty else { return ([], []) }
        let token = generation
        state = .matching(title: title, done: 0, total: rows.count)
        let answers = try await ImportBatch(catalog: catalog).run(rows) { [weak self] done, total, retry in
            guard let self, self.generation == token, self.state.isRunning else { return }
            self.state = .matching(title: title, done: done, total: total, retry: retry)
        }
        try Task.checkCancellation()
        guard answers.count == rows.count else { throw LastWaveError.badResponse(L("Incomplete search.", "Поиск завершён не полностью.")) }
        var tracks = [Track]()
        var missing = [ImportIssue]()
        var matched = Set<ImportedRow>()
        var seen = Set<ImportedRow>()
        for (row, answer) in zip(rows, answers) {
            switch answer {
            case .success(let track):
                if matched.insert(row).inserted { tracks.append(track) }
            case .failure(let reason):
                if seen.insert(row).inserted { missing.append(ImportIssue(row: row, reason: reason)) }
            }
        }
        return (tracks, missing.filter { !matched.contains($0.row) })
    }
}
