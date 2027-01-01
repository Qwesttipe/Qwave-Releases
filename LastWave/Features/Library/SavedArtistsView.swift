import SwiftUI

struct SavedArtistsView: View {
    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @State private var filter = ""
    @State private var importing = false

    var body: some View {
        let artists = services.library.savedArtists
        let saved = artists.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
        Group {
            if artists.isEmpty {
                ContentUnavailableView(
                    L("No Followed Artists", "Пока нет подписок"), systemImage: "music.mic",
                    description: Text(L("Open an artist’s page and tap Follow.",
                                        "Откройте страницу исполнителя и нажмите «Подписаться»."))
                )
            } else {
                List {
                    ForEach(Array(saved.enumerated()), id: \.element.id) { index, artist in
                        row(artist)
                            .cardRow(index: index, count: saved.count)
                            .swipeActions {
                                Button(L("Unfollow", "Отписаться"), systemImage: "person.badge.minus", role: .destructive) {
                                    services.library.setSaved(.artist(artist), false)
                                }
                            }
                    }
                }
                .overlay {
                    if saved.isEmpty {
                        ContentUnavailableView(L("No Results", "Ничего не найдено"), systemImage: "magnifyingglass")
                    }
                }
                .contentMargins(.top, 12, for: .scrollContent)
                .waveList()
                .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: L("Find an artist", "Поиск исполнителя"))
            }
        }
        .wavePage()
        .navigationTitle(L("Artists", "Исполнители"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(L("Import from Spotify", "Импорт из Spotify"), systemImage: "square.and.arrow.down") {
                importing = true
            }
            .secondaryAction()
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .sheet(isPresented: $importing) { ArtistImportView() }
    }

    private func row(_ artist: ArtistSummary) -> some View {
        Button { navigator.open(.artist(artist)) } label: {
            HStack(spacing: 12) {
                Artwork(url: artist.artworkURL, side: Metrics.rowArtwork, isCircle: true)
                Text(artist.name)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
