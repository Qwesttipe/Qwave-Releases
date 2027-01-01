import SwiftUI
import UniformTypeIdentifiers

/// Brings a playlist in from a link or a local file.
struct ImportView: View {
    private static let fileTypes: [UTType] =
        [.json, .commaSeparatedText, .tabSeparatedText, .plainText, .m3uPlaylist] + [UTType(filenameExtension: "m3u8")].compactMap(\.self)

    @Environment(AppServices.self) private var services
    @State private var link = ""
    @State private var isChoosingFile = false
    @State private var playlists = [SpotifyExport]()
    @State private var preparing = false
    @State private var problem: String?

    var body: some View {
        let importer = services.importer
        WaveScrollPage {
            if importer.state != .idle { ImportStateCard(state: importer.state) }
            if preparing { ProgressView(L("Reading Spotify export", "Чтение данных Spotify")) }
            if let problem {
                VStack(alignment: .leading, spacing: 12) {
                    ProblemLabel(problem)
                    Button(L("OK", "ОК")) { self.problem = nil }.secondaryAction()
                }
                .waveCard()
            }
            Group {
                if !playlists.isEmpty {
                    spotifyPreview
                }
                VStack(alignment: .leading, spacing: 12) {
                    WaveSectionTitle(L("From a Link", "По ссылке"))
                    HStack(spacing: 12) {
                        TextField(L("Playlist Link", "Ссылка на плейлист"), text: $link, prompt: .hint("https://"))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit(importLink)
                        PasteButton(payloadType: String.self) { @Sendable strings in
                            Task { @MainActor in link = strings.first ?? link }
                        }
                        .labelStyle(.iconOnly)
                        .accessibilityLabel(L("Paste Playlist Link", "Вставить ссылку на плейлист"))
                        .buttonBorderShape(.capsule)
                        // The system draws its label white, which the light accent of dark mode would hide.
                        .tint(Color(.darkGray))
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 60)
                    .connectedRow(index: 0, count: 1)
                    Text(L(
                        "Public playlists on Spotify, Apple Music and YouTube.",
                        "Поддерживаются общедоступные плейлисты Spotify, Apple Music и YouTube."
                    )).font(.footnote).foregroundStyle(Color.waveSecondary)
                    Button(L("Import", "Импортировать"), action: importLink)
                        .prominentAction()
                        .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ConnectedGroup(
                    title: L("From a File", "Из файла"),
                    footer: L(
                        "Choose Playlist1.json or YourLibrary.json from your extracted Spotify data (up to 25 MiB). CSV, M3U and plain text playlists are also supported.",
                        "Распакуйте архив Spotify и выберите файл Playlist1.json или YourLibrary.json размером до 25 МиБ. Также подойдут плейлисты в формате CSV, M3U или обычного текста."
                    )
                ) {
                    Button { isChoosingFile = true } label: { row(L("Choose File", "Выбрать файл"), symbol: "folder.fill") }.buttonStyle(.plain)
                }
            }
            .disabled(importer.state.isRunning || preparing)
        }
        // A selection far down a multi-list export must reveal the decision card at the top.
        .id(importer.state.isRunning)
        .navigationTitle(L("Import Playlists", "Импорт плейлистов"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: Self.fileTypes) { result in
            switch result {
            case .success(let file): choose(file)
            case .failure: problem = L(
                "Could not open this file. Choose a file available on this device.",
                "Не удалось открыть файл. Выберите файл, доступный на этом устройстве."
            )
            }
        }
    }

    private var spotifyPreview: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            WaveSectionTitle("Spotify")
            Text(L(
                "Select a playlist to search YouTube Music using song titles and artists. Only matching songs are saved. Repeated matches are combined.",
                "Выберите плейлист. Qwave найдёт треки на YouTube Music по названию и исполнителю и сохранит только совпадения без повторов."
            ))
                .font(.footnote).foregroundStyle(Color.waveSecondary)
            ForEach(playlists.indices, id: \.self) { index in
                let playlist = playlists[index]
                Button { importSpotify(playlist) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index + 1). \(playlist.title)").lineLimit(2)
                            Text(L("\(songCount(playlist.count)) · \(playlist.skipped) skipped", "\(songCount(playlist.count)) · пропущено \(playlist.skipped)"))
                                .font(.subheadline).foregroundStyle(Color.waveSecondary)
                        }
                        Spacer()
                        Image(systemName: "square.and.arrow.down").accessibilityHidden(true)
                    }
                    .waveCard()
                }
                .buttonStyle(.plain)
                .disabled(playlist.count == 0)
                .accessibilityHint(L("Search and import matching songs", "Найти и импортировать совпавшие треки"))
            }
            Button(L("Close Preview", "Закрыть предпросмотр")) { playlists = [] }.secondaryAction()
        }
    }

    private func choose(_ file: URL) {
        playlists = []
        problem = nil
        guard file.pathExtension.lowercased() == "json" else {
            services.importer.start(.file(file))
            return
        }
        preparing = true
        Task {
            defer { preparing = false }
            do {
                playlists = try await Task.detached { try SpotifyExport.read(file) }.value
            } catch {
                problem = (error as? SpotifyExport.Problem ?? .unreadable).localizedDescription
            }
        }
    }

    private func importSpotify(_ playlist: SpotifyExport) {
        let importer = services.importer
        preparing = true
        problem = nil
        Task {
            defer { preparing = false }
            do {
                let file = try await Task.detached { try playlist.writeTemporaryCSV() }.value
                let directory = file.deletingLastPathComponent()
                guard !importer.state.isRunning else {
                    try? FileManager.default.removeItem(at: directory)
                    return
                }
                importer.start(.spotifyCSV(file, title: playlist.title))
                // Reading is the first state. Remove the private CSV on matching, failure or cancellation,
                // even if the user has left this screen.
                withObservationTracking {
                    _ = importer.state
                } onChange: {
                    try? FileManager.default.removeItem(at: directory)
                }
            } catch {
                problem = (error as? SpotifyExport.Problem)?.localizedDescription ?? L("Could not prepare this playlist.", "Не удалось подготовить плейлист.")
            }
        }
    }

    private func row(_ title: String, symbol: String) -> some View {
        ValueRow(title: title) { Image(systemName: symbol).foregroundStyle(Color.waveSecondary).accessibilityHidden(true) }
    }

    private func importLink() {
        services.importer.start(.link(link))
        link = ""
    }
}

private struct ImportStateCard: View {
    let state: ImportState
    @State private var review: ImportTarget?

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch state {
            case .idle: EmptyView()
            case .reading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text(L("Reading the playlist", "Чтение плейлиста"))
                }
                Button(L("Cancel", "Отмена")) { services.importer.reset() }.secondaryAction()
            case .destination(let title): chooseDestination(title)
            case .matching(let title, let done, let total, let retry):
                ImportProgress(title: title, done: done, total: total, retry: retry)
                Button(L("Cancel", "Отмена")) { services.importer.reset() }.secondaryAction()
            case .finished(let result): finished(result)
            case .failed(let problem):
                ProblemLabel(problem)
                Button(L("OK", "ОК")) { services.importer.reset() }.secondaryAction()
            }
        }
        .waveCard()
        .sheet(item: $review) { ImportRecoveryView(target: $0) }
    }

    @ViewBuilder
    private func chooseDestination(_ title: String) -> some View {
        Text(L("“\(title)” already exists", "«\(title)» уже есть в медиатеке")).waveFont(.section)
        Text(L("Choose a playlist. Missing songs will appear at the top. Existing songs keep their order. Songs you removed may return.",
               "Выберите плейлист. Недостающие треки появятся в начале. Порядок остальных сохранится. Удалённые вручную песни могут вернуться."))
            .font(.subheadline).foregroundStyle(Color.waveSecondary)
        ForEach(services.library.playlists.filter { $0.hasSameName(as: title) }) { match in
            Button {
                services.importer.selectDestination(match.id)
            } label: {
                HStack(spacing: 12) {
                    Artwork(track: match.tracks.first, side: Metrics.rowArtwork)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Add to “\(match.displayName)”", "Дополнить «\(match.displayName)»"))
                        Text(songCount(match.tracks.count)).font(.subheadline).foregroundStyle(Color.waveSecondary)
                    }
                    Spacer()
                    Image(systemName: "plus.circle").foregroundStyle(Color.waveAccent)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        Button(L("Create a separate copy", "Создать отдельную копию")) {
            services.importer.selectDestination(nil)
        }.secondaryAction()
        Button(L("Cancel", "Отмена")) { services.importer.reset() }.secondaryAction()
    }

    @ViewBuilder
    private func finished(_ result: ImportResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(result.title).waveFont(.section)
            Text(result.isRepair
                 ? L("Added \(songCount(result.found))", "Добавлено треков — \(result.found)")
                 : L("\(songCount(result.found)) imported", "Импортировано треков — \(result.found)"))
                .font(.subheadline).foregroundStyle(Color.waveSecondary)
            if result.isCutShort {
                Text(L(
                    "The public page only lists the first songs. To import the full playlist, choose an exported file.",
                    "На общедоступной странице видны только первые треки. Чтобы импортировать плейлист целиком, выберите файл экспорта."
                ))
                    .font(.subheadline)
                    .foregroundStyle(Color.waveSecondary)
            }
        }
        if !result.missing.isEmpty {
            ImportIssueCounts(issues: result.missing)
            Button(L("Find missing songs", "Найти пропущенные треки"), systemImage: "magnifyingglass") {
                review = result.target
            }.secondaryAction()
        }
        HStack(spacing: 8) {
            Button(L("Open", "Открыть")) {
                navigator.open(result.playlistID.map(Route.userPlaylist) ?? .likedSongs)
                services.importer.reset()
            }
            .prominentAction()
            Button(L("Done", "Готово")) { services.importer.reset() }.secondaryAction()
        }
    }
}

/// What an account holds. Tapping a playlist imports it.
struct AccountPlaylistsView: View {
    let service: MusicService

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let accounts = services.accounts
        LoadingView { @MainActor in
            try await accounts.playlists(of: service)
        } content: { playlists in
            WaveScrollPage {
                ConnectedGroup(footer: L("Tap a playlist to import it.", "Нажмите на плейлист, чтобы импортировать его.")) {
                    row(L("Liked Songs", "Любимые треки"), source: .likedSongs(service)) {
                        Image(systemName: "heart.fill")
                            .frame(width: Metrics.rowArtwork, height: Metrics.rowArtwork)
                            .background(
                                Color.waveControl, in: .rect(cornerRadius: Metrics.artworkRadius(for: Metrics.rowArtwork), style: .continuous)
                            )
                    }
                    ForEach(playlists) { playlist in
                        row(playlist.title, subtitle: playlist.subtitle, source: .playlist(service, id: playlist.id, title: playlist.title)) {
                            Artwork(url: playlist.artworkURL, side: Metrics.rowArtwork)
                        }
                    }
                }
            }
        }
        .wavePage()
        .navigationTitle(service.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, subtitle: String? = nil, source: ImportSource, @ViewBuilder cover: () -> some View) -> some View {
        Button {
            services.importer.reset()
            services.importer.start(source)
            navigator.showImport()
        } label: {
            HStack(spacing: 12) {
                cover().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(2)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Color.waveSecondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Image(systemName: "square.and.arrow.down").foregroundStyle(Color.waveSecondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(services.importer.state.isRunning)
        .accessibilityHint(L("Imports it", "Импортирует плейлист"))
    }
}
