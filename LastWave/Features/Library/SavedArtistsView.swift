import SwiftUI

struct SavedArtistsView: View {
    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @Environment(\.libraryArtists) private var libraryArtists
    @State private var filter = ""

    var body: some View {
        let saved = libraryArtists.saved.filter { matches($0.name) }
        let others = libraryArtists.others.filter { matches($0.name) }
        Group {
            if libraryArtists.count == 0 {
                ContentUnavailableView(
                    L("No Artists", "Исполнителей пока нет"), systemImage: "music.mic",
                    description: Text(L("Save an artist, like a song or import a playlist.",
                                        "Сохраните исполнителя, добавьте трек в любимые или импортируйте плейлист."))
                )
            } else {
                List {
                    if !saved.isEmpty {
                        ListHeading(L("Saved", "Сохранённые"))
                        ForEach(Array(saved.enumerated()), id: \.element.id) { index, artist in
                            row(artist.name, artwork: artist.artworkURL, route: .artist(artist))
                                .cardRow(index: index, count: saved.count)
                        }
                        .onDelete { offsets in
                            for index in offsets { services.library.setSaved(.artist(saved[index]), false) }
                        }
                    }
                    if !others.isEmpty {
                        ListHeading(L("From Your Library", "Из медиатеки"))
                        ForEach(Array(others.enumerated()), id: \.element.id) { index, entry in
                            let route = entry.artist.map(Route.artist) ?? .localArtist(entry.name)
                            row(entry.name, artwork: entry.artworkURL, route: route)
                                .cardRow(index: index, count: others.count)
                        }
                    }
                }
                .overlay {
                    if saved.isEmpty && others.isEmpty {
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
    }

    private func matches(_ name: String) -> Bool {
        filter.isEmpty || name.localizedCaseInsensitiveContains(filter)
    }

    private func row(_ name: String, artwork: URL?, route: Route) -> some View {
        Button { navigator.open(route) } label: {
            HStack(spacing: 12) {
                Artwork(url: artwork, side: Metrics.rowArtwork, isCircle: true)
                Text(name)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct LibraryArtistSongs: View {
    let name: String
    @Environment(AppServices.self) private var services

    var body: some View {
        let library = services.library
        let tracks = LibraryArtists.songs(named: name, liked: library.liked, playlists: library.playlists.map(\.tracks))
        ArtistTrackList(title: name, tracks: tracks)
    }
}
