import SwiftUI

struct UserPlaylistView: View {
    let id: UserPlaylist.ID

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var sort = SongSort.original
    @State private var name = ""
    @State private var isRenaming = false
    @State private var isDeleting = false
    @State private var showsRecovery = false
    @State private var isScrolled = false

    var body: some View {
        if let playlist = services.library.playlists.first(where: { $0.id == id }) {
            list(playlist)
        } else {
            ContentUnavailableView(L("Playlist Not Found", "Плейлист не найден"), systemImage: "music.note.list")
                .wavePage()
        }
    }

    private func list(_ playlist: UserPlaylist) -> some View {
        SongList(
            tracks: playlist.tracks,
            sort: sort,
            remove: { services.library.removeTracks(at: $0, from: id) },
            move: { services.library.moveTracks(in: id, fromOffsets: $0, toOffset: $1) }
        ) {
            header(playlist).openRow()
            if playlist.tracks.isEmpty {
                ContentUnavailableView(
                    L("No Songs Yet", "Треков пока нет"), systemImage: "music.note",
                    description: Text(L("Choose Add to Playlist from the menu of any song.", "В меню любого трека выберите «Добавить в плейлист»."))
                )
                .openRow()
            }
        }
        .onScrollDistance { distance in
            let isPast = distance > Metrics.detailArtwork
            if isPast != isScrolled { withAnimation(.smooth) { isScrolled = isPast } }
        }
        .wavePage()
        .navigationTitle(playlist.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The name is already in the header, so the bar shows it only once that has scrolled away.
            ToolbarItem(placement: .principal) {
                Text(playlist.displayName)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(isScrolled ? 1 : 0)
                    .accessibilityHidden(!isScrolled)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if !playlist.tracks.isEmpty { EditButton() }
                Menu(L("More", "Ещё"), systemImage: "ellipsis") {
                    Button(L("Find missing songs", "Найти пропущенные треки"), systemImage: "magnifyingglass") {
                        showsRecovery = true
                    }
                    if !playlist.tracks.isEmpty {
                        SongSortPicker(sort: $sort, originalName: L("Playlist Order", "Порядок в плейлисте"))
                    }
                    Button(L("Rename…", "Переименовать…"), systemImage: "pencil") {
                        name = playlist.displayName
                        isRenaming = true
                    }
                    Button(L("Delete Playlist…", "Удалить плейлист…"), systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                .confirmationDialog(playlist.deletionPrompt, isPresented: $isDeleting, titleVisibility: .visible) {
                    Button(L("Delete Playlist", "Удалить плейлист"), role: .destructive) {
                        dismiss()
                        services.library.deletePlaylist(id)
                    }
                    Button(L("Cancel", "Отмена"), role: .cancel) {}
                }
            }
        }
        .sheet(isPresented: $showsRecovery) { ImportRecoveryView(target: .playlist(id)) }
        .playlistNameAlert(L("Rename Playlist", "Переименовать плейлист"), isPresented: $isRenaming, name: $name, confirm: L("Rename", "Переименовать"), fallback: playlist.displayName) {
            services.library.renamePlaylist(id, to: $0)
        }
    }

    private func header(_ playlist: UserPlaylist) -> some View {
        let isWide = sizeClass == .regular
        let layout = isWide ? AnyLayout(HStackLayout(spacing: Metrics.sectionGap)) : AnyLayout(VStackLayout(spacing: Metrics.gridGap))
        return layout {
            Artwork(track: playlist.tracks.first, side: Metrics.detailArtwork)
            VStack(alignment: isWide ? .leading : .center, spacing: 4) {
                Text(playlist.displayName)
                    .waveFont(.display)
                    .accessibilityAddTraits(.isHeader)
                Text(summary(playlist.tracks))
                    .font(.footnote)
                    .foregroundStyle(Color.waveSecondary)
            }
            .multilineTextAlignment(isWide ? .leading : .center)
        }
        .frame(maxWidth: .infinity, alignment: isWide ? .leading : .center)
        .padding(.top, 12)
    }

    private func summary(_ tracks: [Track]) -> String {
        let seconds = tracks.reduce(0) { $0 + ($1.duration ?? 0) }
        guard seconds >= 60 else { return songCount(tracks.count) }
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(QwaveLanguage.current.locale))
        return "\(songCount(tracks.count)) · \(length)"
    }
}
