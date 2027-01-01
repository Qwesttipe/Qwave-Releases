import SwiftUI

struct MyPlaylistsView: View {
    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let library = services.library
        List {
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
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .waveList()
        .wavePage()
        .navigationTitle(L("My Playlists", "Мои плейлисты"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LibraryPlaylistRow: View {
    let playlist: UserPlaylist

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @State private var isDeleting = false

    var body: some View {
        HStack(spacing: 4) {
            Button { navigator.open(.userPlaylist(playlist.id)) } label: { PlaylistRow(playlist: playlist) }
                .buttonStyle(.plain)
            Menu(L("More", "Ещё"), systemImage: "ellipsis") {
                Button(L("Delete Playlist…", "Удалить плейлист…"), systemImage: "trash", role: .destructive) {
                    isDeleting = true
                }
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
            .accessibilityLabel(L("Options for \(playlist.displayName)", "Действия с «\(playlist.displayName)»"))
            .accessibilityValue(songCount(playlist.tracks.count))
            .confirmationDialog(playlist.deletionPrompt, isPresented: $isDeleting, titleVisibility: .visible) {
                Button(L("Delete Playlist", "Удалить плейлист"), role: .destructive) { services.library.deletePlaylist(playlist.id) }
                Button(L("Cancel", "Отмена"), role: .cancel) {}
            }
        }
    }
}

extension UserPlaylist {
    var deletionPrompt: String {
        let count = songCount(tracks.count)
        return L("Delete “\(displayName)” (\(count))?", "Удалить «\(displayName)» (\(count))?")
    }
}
