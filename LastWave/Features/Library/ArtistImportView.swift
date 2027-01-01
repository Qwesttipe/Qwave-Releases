import SwiftUI
import UniformTypeIdentifiers

struct ArtistImportView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var reading = false
    @State private var names: [String] = []
    @State private var results: [String: ArtistImport.Match] = [:]
    @State private var problem: String?
    @State private var run = 0
    @State private var searching = false
    @State private var attempted = false

    private var additions: [ArtistSummary] {
        ArtistImport.additions(names.compactMap { results[$0] }, saved: services.library.savedArtists)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(L("Choose JSON file", "Выбрать JSON"), systemImage: "doc") { choosing = true }
                        .disabled(searching || reading)
                    if reading { ProgressView() }
                    if let problem { ProblemLabel(problem) }
                } footer: {
                    Text(L("Choose your Spotify artists file or YourLibrary.json. Search sends only artist names to YouTube Music. Nothing is saved until you confirm.",
                           "Выберите файл исполнителей Spotify или YourLibrary.json. При поиске в YouTube Music отправляются только имена. Подписки сохранятся после подтверждения."))
                }
                if !names.isEmpty {
                    controls
                    Section {
                        ForEach(names, id: \.self) { name in row(name) }
                    } header: {
                        Text(L("Artists · \(names.count)", "Исполнители · \(names.count)"))
                    }
                }
            }
            .waveList()
            .wavePage()
            .navigationTitle(L("Import artists", "Импорт исполнителей"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close", "Закрыть")) { dismiss() }
                }
            }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): load(url)
                case .failure: problem = L("Unable to open the file.", "Не удалось открыть файл.")
                }
            }
            .task(id: run) {
                guard searching else { return }
                await search()
            }
        }
    }

    @ViewBuilder private var controls: some View {
        let count = additions.count
        Section {
            if searching {
                ProgressView(value: Double(results.count), total: Double(names.count)) {
                    Text(L("Checked \(results.count) of \(names.count)", "Проверено \(results.count) из \(names.count)"))
                }
                Button(L("Stop search", "Остановить поиск")) {
                    searching = false
                    run += 1
                }
            } else {
                if results.count < names.count {
                    Button(attempted ? L("Retry remaining artists", "Повторить поиск оставшихся")
                                     : L("Find on YouTube Music", "Найти в YouTube Music")) {
                        attempted = true
                        searching = true
                        problem = nil
                        run += 1
                    }
                }
                if !results.isEmpty {
                    Button(L("Follow selected (\(count))", "Подписаться на выбранных (\(count))")) {
                        let selected = additions
                        guard !selected.isEmpty else { return }
                        services.library.merge(LibraryBackup(savedArtists: selected))
                        dismiss()
                    }
                    .disabled(count == 0)
                }
            }
        } footer: {
            if !results.isEmpty {
                Text(L("Tap a name to check the profile or skip it. Existing subscriptions stay unchanged.",
                       "Нажмите на имя, чтобы проверить профиль или пропустить его. Текущие подписки сохранятся."))
            }
        }
    }

    @ViewBuilder private func row(_ name: String) -> some View {
        if let match = results[name], !match.options.isEmpty {
            NavigationLink {
                ArtistChoice(match: match, selection: Binding(
                    get: { results[name]?.selectedID },
                    set: { results[name]?.selectedID = $0 }
                ))
            } label: {
                HStack(spacing: 12) {
                    Artwork(url: match.choice?.artworkURL, side: Metrics.rowArtwork, isCircle: true)
                    VStack(alignment: .leading) {
                        Text(name)
                        if let artist = match.choice {
                            Text(services.library.isSaved(.artist(artist))
                                 ? L("Already following", "Уже подписаны") : artist.name)
                                .font(.subheadline).foregroundStyle(Color.waveSecondary)
                        } else {
                            Text(L("Not selected", "Не выбран")).font(.subheadline).foregroundStyle(Color.waveSecondary)
                        }
                    }
                    Spacer()
                    if match.choice != nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.waveAccent) }
                }
            }
        } else {
            HStack {
                Text(name)
                Spacer()
                if results[name] != nil {
                    Text(L("No results", "Не найден")).font(.footnote).foregroundStyle(Color.waveSecondary)
                }
            }
        }
    }

    private func load(_ file: URL) {
        reading = true
        names = []
        results = [:]
        problem = nil
        attempted = false
        Task {
            defer { reading = false }
            do {
                names = try await Task.detached { try ArtistImport.read(file) }.value
            } catch ArtistImport.Problem.tooMany {
                problem = L("Choose up to 2,000 artists per file.", "В одном файле может быть до 2 000 исполнителей.")
            } catch SpotifyExport.Problem.tooLarge {
                problem = SpotifyExport.Problem.tooLarge.localizedDescription
            } catch {
                problem = L("No followed artists found. Choose an artists JSON file.",
                            "Подписки не найдены. Выберите JSON со списком исполнителей.")
            }
        }
    }

    private func search() async {
        var failures = 0
        for name in names where results[name] == nil {
            if Task.isCancelled { return }
            do {
                let page = try await services.catalog.search(name, scope: .artists)
                try Task.checkCancellation()
                var match = ArtistImport.Match(name: name, page: page)
                if match.choice == nil, let other = SongMatcher.alternativeArtist(name) {
                    var all = match.options
                    do {
                        let more = try await services.catalog.search(other, scope: .artists)
                        all += ArtistImport.Match(name: name, page: more).options
                    } catch {
                        if all.isEmpty { throw error }
                    }
                    try Task.checkCancellation()
                    match = ArtistImport.Match(name: name, page: SearchResults(artists: all))
                }
                results[name] = match
                failures = 0
            } catch {
                if Task.isCancelled { return }
                failures += 1
                if failures >= 3 { break }
            }
            do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        if results.count < names.count {
            problem = L("Some searches failed. Check your connection and retry.",
                        "Не все запросы прошли. Проверьте соединение и повторите поиск.")
        }
        searching = false
    }
}

private struct ArtistChoice: View {
    let match: ArtistImport.Match
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button(L("Skip this artist", "Пропустить исполнителя")) {
                selection = nil
                dismiss()
            }
            ForEach(match.options) { artist in
                Button {
                    selection = artist.id
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Artwork(url: artist.artworkURL, side: Metrics.rowArtwork, isCircle: true)
                        VStack(alignment: .leading) {
                            Text(artist.name)
                            if let subtitle = artist.subtitle {
                                Text(subtitle).font(.footnote).foregroundStyle(Color.waveSecondary)
                            }
                        }
                        Spacer()
                        if selection == artist.id { Image(systemName: "checkmark").foregroundStyle(Color.waveAccent) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .waveList()
        .wavePage()
        .navigationTitle(match.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
