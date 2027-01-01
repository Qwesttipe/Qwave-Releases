import SwiftUI

struct LibraryView: View {
    @Environment(\.libraryArtists) private var libraryArtists
    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let library = services.library
        List {
            HStack(spacing: 12) {
                TabBackButton()
                Text(L("Library", "Медиатека"))
                    .waveFont(.display)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.vertical, 12)
            .openRow()
            tiles(library)
                .buttonStyle(.plain)
                .openRow()

            ListHeading(L("Playlists", "Плейлисты"))
            NewPlaylistButton { name in
                navigator.open(.userPlaylist(library.createPlaylist(named: name, tracks: []).id))
            }
            .cardRow(index: 0, count: library.playlists.count + 2)
            Button { navigator.open(.importing) } label: { NewPlaylistLabel(title: L("Import Playlist", "Импорт плейлиста"), symbol: "square.and.arrow.down") }
                .buttonStyle(.plain)
                .cardRow(index: 1, count: library.playlists.count + 2)
            ForEach(Array(library.playlists.enumerated()), id: \.element.id) { index, playlist in
                LibraryPlaylistRow(playlist: playlist)
                    .cardRow(index: index + 2, count: library.playlists.count + 2)
            }

            if !library.savedAlbums.isEmpty {
                ListHeading(L("Recently Added", "Недавно добавленные"))
                AlbumGrid(albums: Array(library.savedAlbums.prefix(sizeClass == .regular ? 8 : 6))) { _ in }
                    .openRow()
            }
        }
        .waveList()
        .wavePage()
        .navigationTitle(L("Library", "Медиатека"))
        .toolbar(.hidden, for: .navigationBar)
    }

    private func tiles(_ library: any LibraryStoring) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : sizeClass == .regular ? 4 : 2
        return VStack(spacing: 12) {
            wideTile(L("Liked Songs", "Любимые треки"), symbol: "heart.fill", detail: songCount(library.liked.count), covers: library.liked, to: .likedSongs)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                tile(L("Albums", "Альбомы"), symbol: "square.stack.fill", count: library.savedAlbums.count, to: .savedAlbums)
                tile(L("Artists", "Исполнители"), symbol: "music.mic", count: libraryArtists.count, to: .savedArtists)
                tile(L("Podcasts", "Подкасты"), symbol: "mic.fill", count: services.podcastStore.followed.count, to: .podcasts)
                tile(L("Settings", "Настройки"), symbol: "gearshape.fill", to: .settings)
            }
            wideTile(
                L("History", "История"), symbol: "clock.fill", detail: counted(library.history.count, "play"),
                covers: lastPlayed(library.history), to: .history
            )
        }
    }

    /// Without repeats, since a song on repeat fills the history.
    private func lastPlayed(_ history: [HistoryEntry]) -> [Track] {
        history.prefix(50).reduce(into: []) { songs, entry in
            if !songs.contains(where: { $0.id == entry.track.id }) { songs.append(entry.track) }
        }
    }

    private func wideTile(_ title: String, symbol: String, detail: String, covers: [Track], to route: Route) -> some View {
        Button { navigator.open(route) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    TileSymbol(name: symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).waveFont(.title)
                        Text(detail).font(.subheadline).foregroundStyle(Color.waveSecondary)
                    }
                }
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: -32) {
                        ForEach(Array(covers.prefix(3).enumerated()), id: \.element.id) { index, track in
                            Artwork(track: track, side: 72)
                                .shadow(color: .black.opacity(0.2), radius: 6)
                                .zIndex(Double(-index))
                        }
                    }
                }
            }
            .waveCard(padding: 16)
            .contentShape(.rect)
        }
    }

    private func tile(_ title: String, symbol: String, count: Int? = nil, to route: Route) -> some View {
        Button { navigator.open(route) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TileSymbol(name: symbol)
                    Spacer(minLength: 0)
                    if let count { Text(count, format: .number).waveFont(.number).lineLimit(1) }
                }
                Text(title).waveFont(.section).lineLimit(2, reservesSpace: true)
            }
            .minimumScaleFactor(0.7)
            .waveCard(padding: 16)
            .contentShape(.rect)
        }
        .accessibilityLabel(title)
        .accessibilityValue(count?.formatted(.number.locale(QwaveLanguage.current.locale)) ?? "")
    }
}

private struct TileSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.headline)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
            .background(Color.waveControl, in: .rect(cornerRadius: Metrics.artworkRadius(for: Metrics.minTapTarget), style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct LibraryPlaylistRow: View {
    let playlist: UserPlaylist

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @State private var isDeleting = false

    var body: some View {
        Button { navigator.open(.userPlaylist(playlist.id)) } label: { PlaylistRow(playlist: playlist) }
            .buttonStyle(.plain)
            .swipeActions {
                // Not marked destructive: that would slide the row away before the question is answered.
                Button(L("Delete", "Удалить"), systemImage: "trash") { isDeleting = true }.tint(.red)
            }
            .confirmationDialog(L("Delete “\(playlist.displayName)”?", "Удалить «\(playlist.displayName)»?"), isPresented: $isDeleting, titleVisibility: .visible) {
                Button(L("Delete Playlist", "Удалить плейлист"), role: .destructive) { services.library.deletePlaylist(playlist.id) }
                Button(L("Cancel", "Отмена"), role: .cancel) {}
            }
    }
}
