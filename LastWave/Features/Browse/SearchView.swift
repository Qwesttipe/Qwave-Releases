import SwiftUI

struct SearchView: View {
    @Environment(AppServices.self) private var services

    var body: some View { SearchScreen(model: SearchModel(catalog: services.catalog)) }
}

private struct SearchScreen: View {
    @State var model: SearchModel
    /// The text this page put into the field, which tells typing from a query set by another screen.
    @State private var ownText: String?
    @FocusState private var isFocused: Bool

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Metrics.gridGap) {
                searchHeader
                field
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.top, Metrics.gridGap)
            .padding(.bottom, 8)
            if model.submitted != nil { ScopeChips(model: model) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .readableWidth()
        .animation(.snappy, value: isFocused)
        .scrollDismissesKeyboard(.immediately)
        .tabScreen()
        .navigationTitle(L("Search", "Поиск"))
        .onChange(of: navigator.searchQuery) { openForeignQuery() }
        .onAppear { openForeignQuery() }
    }

    private var searchHeader: some View {
        HStack(spacing: 12) {
            TabBackButton(action: { backFromSearch() })
            Text(L("Search", "Поиск")).waveFont(.display).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            NavigationLink(value: Route.recognition) {
                Label(L("Name a Song", "Узнать песню"), systemImage: "waveform.badge.magnifyingglass")
            }
            .buttonStyle(WaveCircleStyle(isGlass: true))
        }
    }

    private var field: some View {
        WaveSearchField(
            hint: L("Songs, artists, albums", "Треки, исполнители, альбомы"), text: Binding { navigator.searchQuery } set: { enter($0) }, isFocused: $isFocused
        )
        .onSubmit { run(navigator.searchQuery) }
    }

    @ViewBuilder
    private var content: some View {
        let typed = navigator.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if let query = model.submitted {
            SearchResultsView(model: model, query: query)
        } else if typed.isEmpty {
            SearchLanding(run: run)
        } else {
            suggestions(typed)
        }
    }

    private func suggestions(_ typed: String) -> some View {
        let texts = [typed] + model.suggestions.filter { $0 != typed }
        return ScrollView {
            VStack(spacing: Metrics.connectedGap) {
                ForEach(Array(texts.enumerated()), id: \.element) { index, text in
                    HStack(spacing: 0) {
                        Button { run(text) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "magnifyingglass").foregroundStyle(Color.waveSecondary).accessibilityHidden(true)
                                Text(text).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, Metrics.gridGap)
                            .padding(.vertical, 8)
                            .frame(minHeight: 52)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button {
                            enter(text)
                            isFocused = true
                        } label: {
                            Image(systemName: "arrow.up.backward")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.waveSecondary)
                                .frame(width: 52, height: 52)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Edit “\(text)”", "Изменить запрос «\(text)»"))
                    }
                    .tintedRow(index: index, count: texts.count)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, 8)
        }
    }

    private func backFromSearch() {
        if TabHistory.clearsSearch(query: navigator.searchQuery, focused: isFocused) {
            isFocused = false
            enter("")
        } else {
            navigator.previousTab()
        }
    }

    private func enter(_ text: String) {
        ownText = text
        navigator.searchQuery = text
        model.edit(text)
    }

    private func run(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isFocused = false
        ownText = query
        navigator.searchQuery = query
        services.library.recordSearch(query)
        model.submit(query)
    }

    private func openForeignQuery() {
        if navigator.searchQuery != ownText { model.submit(navigator.searchQuery) }
    }
}

/// Nothing is fetched or suggested until the user enters a query.
private struct SearchLanding: View {
    let run: (String) -> Void
    @Environment(AppServices.self) private var services

    var body: some View {
        let recent = services.library.recentSearches
        ScrollView {
            if !recent.isEmpty {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ShelfHeader(title: L("Recent", "Недавние запросы"), button: (
                        title: L("Clear", "Очистить"), action: { services.library.clearRecentSearches() }
                    ))
                    .padding(.bottom, 8)
                    ForEach(recent, id: \.self) { query in
                        Button { run(query) } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(Color.waveSecondary)
                                    .accessibilityHidden(true)
                                Text(query).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 48)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Metrics.margin)
                .padding(.top, Metrics.gridGap)
                .padding(.bottom, Metrics.sectionGap)
            }
        }
    }
}

private struct ScopeChips: View {
    let model: SearchModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { scope in
                    let isSelected = scope == model.scope
                    Button(scope.title) { model.select(scope) }
                        .buttonStyle(ChipStyle(isOn: isSelected))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .safeAreaPadding(.horizontal, Metrics.margin)
        .sensoryFeedback(.selection, trigger: model.scope)
    }
}

private struct SearchResultsView: View {
    let model: SearchModel
    let query: String

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if let found = model.results[model.scope] {
            let items = found.items(in: model.scope)
            if model.scope == .all, !found.isEmpty {
                overview(found)
            } else if items.isEmpty {
                ContentUnavailableView(L("No Results", "Ничего не найдено"), systemImage: "magnifyingglass",
                                       description: Text(L("No results for “\(query)”.", "По запросу «\(query)» ничего не найдено.")))
            } else {
                list(items)
            }
        } else if let failure = model.failure {
            ContentUnavailableView {
                Label(L("Couldn't Load This", "Не удалось загрузить"), systemImage: "wifi.exclamationmark")
            } description: {
                Text(failure)
            } actions: {
                Button(L("Try Again", "Повторить")) { model.select(model.scope) }.secondaryAction()
            }
        } else {
            ProgressView()
        }
    }

    private func overview(_ found: SearchResults) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Metrics.sectionGap) {
                if let top = found.topResult { topResult(top).padding(.horizontal, Metrics.margin) }
                ForEach([SearchScope.songs, .albums, .artists, .playlists, .videos]) { scope in
                    let items = found.items(in: scope)
                    if !items.isEmpty {
                        ShelfView(
                            shelf: Shelf(id: scope.rawValue, title: scope.title, style: scope == .songs || scope == .videos ? .songs : .cards, items: items),
                            playsWholeShelf: false,
                            seeAll: { model.select(scope) }
                        )
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, Metrics.sectionGap)
        }
    }

    private func topResult(_ item: CatalogItem) -> some View {
        Button { open(item) } label: {
            CoverColors(url: item.artworkURL) { tint in
                HStack(spacing: Metrics.gridGap) {
                    Artwork(url: item.artworkURL, side: 96, isCircle: item.isArtist, track: item.track)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Top Result", "Лучшее совпадение")).waveFont(.label).foregroundStyle(Color.waveSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(item.title).waveFont(.title).lineLimit(2)
                            if item.isExplicit { ExplicitBadge() }
                        }
                        Text(item.labelledCaption).font(.subheadline).foregroundStyle(Color.waveSecondary).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                }
                .padding(Metrics.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: tint.field, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: Metrics.cardRadius, style: .continuous)
                )
            }
        }
        .buttonStyle(.plain)
        .itemActions(item)
    }

    private func list(_ items: [CatalogItem]) -> some View {
        List(Array(items.enumerated()), id: \.element.id) { index, item in
            let row = ItemRow(item: item) { open(item) }.tintedListRow(index: index, count: items.count)
            if case .track(let track) = item { row.queueSwipe(track, player: services.player) } else { row }
        }
        .listStyle(.plain)
        .listRowSpacing(Metrics.connectedGap)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 8, for: .scrollContent)
    }

    private func open(_ item: CatalogItem) {
        if case .track(let track) = item {
            services.player.play([track], startingAt: 0)
        } else if let route = item.route {
            navigator.open(route)
        }
    }
}

private extension SearchScope {
    var title: String {
        switch self {
        case .all: L("All", "Все")
        case .songs: L("Songs", "Треки")
        case .videos: L("Videos", "Видео")
        case .albums: L("Albums", "Альбомы")
        case .artists: L("Artists", "Исполнители")
        case .playlists: L("Playlists", "Плейлисты")
        }
    }
}

private extension SearchResults {
    func items(in scope: SearchScope) -> [CatalogItem] {
        switch scope {
        case .all: []
        case .songs: tracks.map(CatalogItem.track)
        case .videos: videos.map(CatalogItem.track)
        case .albums: albums.map(CatalogItem.album)
        case .artists: artists.map(CatalogItem.artist)
        case .playlists: playlists.map(CatalogItem.playlist)
        }
    }
}
