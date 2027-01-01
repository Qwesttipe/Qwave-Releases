import SwiftUI
import UniformTypeIdentifiers

struct ImportProgress: View {
    let title: String
    let done: Int
    let total: Int
    let retry: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).waveFont(.section)
            if retry { Text(L("Checking missing songs again", "Повторный поиск пропущенных треков")).font(.subheadline) }
            ProgressView(value: Double(done), total: Double(max(total, 1))).tint(Color.waveAccent)
            Text(L("\(done) of \(songCount(total))", "Обработано треков — \(done) из \(total)"))
                .font(.subheadline).monospacedDigit().foregroundStyle(Color.waveSecondary)
        }
    }
}

private extension ImportFailure {
    var label: String {
        switch self {
        case .network: L("Network or service error", "Ошибка сети или сервиса")
        case .empty: L("No search results", "Поиск ничего не вернул")
        case .mismatch: L("No reliable match", "Нет точного совпадения")
        }
    }
}

struct ImportIssueCounts: View {
    let issues: [ImportIssue]

    var body: some View {
        let counts = Dictionary(grouping: issues, by: \.reason)
        VStack(alignment: .leading, spacing: 6) {
            ForEach([ImportFailure.network, .empty, .mismatch], id: \.self) { reason in
                if let group = counts[reason] {
                    HStack {
                        Text(reason.label)
                        Spacer()
                        Text(group.count, format: .number).monospacedDigit()
                    }
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.waveSecondary)
    }
}

/// Presented from both the import report and a playlist. Always re-read the live
/// list by ID because a repair may have completed while the sheet was closed.
struct ImportRecoveryView: View {
    let target: ImportTarget

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var selected: ImportIssue?

    private var playlist: UserPlaylist? {
        guard case .playlist(let id) = target else { return nil }
        return services.library.playlists.first { $0.id == id }
    }

    private var report: ImportResult? {
        if case .finished(let result) = services.importer.state, result.target == target { return result }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                if let playlist {
                    review(title: playlist.displayName, issues: playlist.importIssues)
                } else if target == .likes {
                    review(title: L("Liked Songs", "Любимые треки"), issues: services.library.likedImportIssues)
                } else {
                    ProblemLabel(L("Playlist no longer exists.", "Плейлист удалён."))
                }
            }
            .waveList()
            .wavePage()
            .navigationTitle(L("Missing songs", "Пропущенные треки"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done", "Готово")) { dismiss() }
                }
            }
            .navigationDestination(item: $selected) { issue in
                ManualImportSearch(issue: issue, target: target)
            }
        }
    }

    @ViewBuilder
    private func review(title: String, issues: [ImportIssue]?) -> some View {
        let importer = services.importer
        Section {
            Text(title).waveFont(.section)
            if importer.state.isRunning {
                if importer.repairing == target {
                    if case .matching(let name, let done, let total, let retry) = importer.state {
                        ImportProgress(title: name, done: done, total: total, retry: retry)
                    } else {
                        ProgressView(L("Comparing songs", "Сверка треков"))
                    }
                    Button(L("Cancel", "Отмена")) { importer.reset() }
                } else {
                    Text(L("Another import is in progress.", "Сейчас идёт другой импорт."))
                }
            } else {
                if importer.repairing == target, case .failed(let message) = importer.state {
                    ProblemLabel(message)
                }
                if let result = report, result.isRepair {
                    Text(L("Added \(songCount(result.found))", "Добавлено треков — \(result.found)")).font(.subheadline)
                }
                if let issues, !issues.isEmpty {
                    ImportIssueCounts(issues: issues)
                    Button(L("Find missing songs", "Найти пропущенные треки"), systemImage: "arrow.clockwise") {
                        importer.retry(target, original: nil)
                    }
                } else if issues != nil, playlist?.importWasPartial != true {
                    Label(L("No missing songs left", "Пропущенных треков не осталось"), systemImage: "checkmark.circle")
                }
            }
        }
        if !importer.state.isRunning {
            if let issues, !issues.isEmpty {
                Section {
                    ForEach(issues) { issue in
                        Button { selected = issue } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(issue.row.trackLabel).font(.headline)
                                    if !issue.row.artist.isEmpty { Text(issue.row.artist).font(.subheadline) }
                                    Text(issue.reason.label).font(.footnote).foregroundStyle(Color.waveSecondary)
                                }
                                Spacer()
                                Image(systemName: "magnifyingglass").foregroundStyle(Color.waveSecondary)
                            }
                            .padding(.vertical, 4)
                            .contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                } header: {
                    Text(L("Select a song to match manually", "Нажмите на трек для ручного поиска"))
                }
            }
            if case .playlist = target, issues == nil || playlist?.importWasPartial == true {
                if playlist?.importWasPartial == true {
                    Label(L("The public page returned only part of the list. This report covers those songs only.",
                            "На публичной странице доступна только часть списка. В отчёте учтены только эти песни."),
                          systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
                OriginalPlaylistPicker(target: target, title: title)
            }
        }
    }
}

private struct OriginalPlaylistPicker: View {
    let target: ImportTarget
    let title: String

    @Environment(AppServices.self) private var services
    @State private var selecting = false
    @State private var loading = false
    @State private var exports: [SpotifyExport] = []
    @State private var problem: String?
    @State private var index: Int?
    @State private var confirm = false

    var body: some View {
        Section {
            Text(L(
                "For a Spotify playlist, select its original JSON to compare songs. Missing songs will appear at the top, including songs you removed.",
                "Если плейлист из Spotify, выберите исходный JSON для сверки. Пропущенные треки появятся в начале списка. Удалённые вручную песни могут вернуться."
            )).font(.subheadline).foregroundStyle(Color.waveSecondary)
            if loading { ProgressView() }
            if let problem { ProblemLabel(problem) }
            Button(L("Choose Spotify JSON", "Выбрать JSON Spotify"), systemImage: "doc") { selecting = true }
                .disabled(loading)
                .fileImporter(isPresented: $selecting, allowedContentTypes: [.json]) { result in
                    guard case .success(let url) = result else {
                        problem = L("Could not open file.", "Не удалось открыть файл.")
                        return
                    }
                    load(url)
                }
        }
        if !exports.isEmpty {
            Section {
                ForEach(exports.indices, id: \.self) { i in
                    let list = exports[i]
                    Button {
                        index = i
                        confirm = true
                    } label: {
                        VStack(alignment: .leading) {
                            Text("\(i + 1). \(list.title)")
                            Text(songCount(list.count)).font(.subheadline).foregroundStyle(Color.waveSecondary)
                        }
                    }
                    .disabled(list.count == 0)
                }
            } header: { Text(L("Select the original playlist", "Выберите исходный плейлист")) }
            .confirmationDialog(L("Compare and add songs?", "Сверить и добавить песни?"), isPresented: $confirm, titleVisibility: .visible) {
                Button(L("Compare and add", "Сверить и добавить")) {
                    guard let index, exports.indices.contains(index) else { return }
                    let songs = exports[index].songs.map { ImportedRow(title: $0.title, artist: $0.artist) }
                    services.importer.retry(target, original: songs)
                }
                Button(L("Cancel", "Отмена"), role: .cancel) {}
            } message: {
                if let index, exports.indices.contains(index) { Text("\(exports[index].title) → \(title)") }
            }
        }
    }

    private func load(_ file: URL) {
        exports = []
        index = nil
        problem = nil
        loading = true
        Task {
            defer { loading = false }
            do {
                exports = try await Task.detached { try SpotifyExport.read(file) }.value
            } catch {
                problem = (error as? SpotifyExport.Problem ?? .unreadable).localizedDescription
            }
        }
    }
}

private extension ImportedRow {
    var trackLabel: String { title.isEmpty ? videoID ?? L("Untitled", "Без названия") : title }
}

private struct ManualImportSearch: View {
    let issue: ImportIssue
    let target: ImportTarget
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var request = UUID()
    @State private var tracks: [Track] = []
    @State private var searching = true
    @State private var problem: String?
    @State private var initialized = false

    var body: some View {
        List {
            Section {
                Text(issue.row.trackLabel).font(.headline)
                if !issue.row.artist.isEmpty { Text(issue.row.artist).foregroundStyle(Color.waveSecondary) }
                HStack {
                    TextField(L("Title or artist", "Название или исполнитель"), text: $query)
                        .autocorrectionDisabled().submitLabel(.search)
                        .onSubmit { request = UUID() }
                    Button { request = UUID() } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L("Search", "Найти"))
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if searching {
                ProgressView()
            } else if let problem {
                ProblemLabel(problem)
            } else if tracks.isEmpty {
                Text(L("No results. Try a shorter query.", "Нет результатов. Попробуйте сократить запрос."))
            } else {
                Section {
                    ForEach(tracks) { track in
                        Button { choose(track) } label: {
                            HStack(spacing: 12) {
                                Artwork(track: track, side: Metrics.rowArtwork)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(track.title).font(.headline).lineLimit(2)
                                    Text(track.artistLine).font(.subheadline).lineLimit(2)
                                    Text(detail(track)).font(.caption).foregroundStyle(Color.waveSecondary).lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "plus.circle").foregroundStyle(Color.waveAccent)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(services.importer.state.isRunning)
                    }
                } header: { Text(L("Choose a recording", "Выберите запись")) }
            }
        }
        .waveList()
        .wavePage()
        .navigationTitle(L("Find a match", "Выбрать трек"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: request) { await search(request) }
    }

    private func detail(_ track: Track) -> String {
        var parts = [track.isVideo ? L("Video", "Видео") : L("Song", "Трек")]
        if let seconds = track.duration, (1..<86400).contains(seconds) {
            parts.append(String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60))
        }
        if let album = track.album?.title { parts.append(album) }
        return parts.joined(separator: " · ")
    }

    private func choose(_ track: Track) {
        if services.importer.choose(track, for: issue, in: target) {
            dismiss()
        } else {
            problem = L("List changed. Reopen the report.", "Список изменился. Откройте отчёт заново.")
        }
    }

    private func search(_ token: UUID) async {
        if !initialized {
            initialized = true
            query = [issue.row.trackLabel, issue.row.artist].filter { !$0.isEmpty }.joined(separator: " ")
        }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searching = true
        tracks = []
        problem = nil
        defer { if token == request { searching = false } }
        guard !text.isEmpty else { return }
        do {
            let page = try await services.catalog.search(text, scope: .all)
            var found = page.tracks + page.videos
            if case .track(let top)? = page.topResult { found.insert(top, at: 0) }
            try Task.checkCancellation()
            if token == request {
                tracks = MusicParser.unique(found.filter { $0.podcast == nil && !$0.id.isEmpty })
            }
        } catch {
            if !Task.isCancelled, token == request { problem = displayError(error) }
        }
    }
}
