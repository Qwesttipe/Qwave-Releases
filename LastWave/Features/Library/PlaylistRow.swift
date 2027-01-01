import SwiftUI

/// Cover, name and a line under it, for the Library and the "Add to Playlist" sheet.
struct PlaylistRow: View {
    let playlist: UserPlaylist

    var body: some View {
        HStack(spacing: 12) {
            // The first song's cover stands for the playlist, which has none of its own.
            Artwork(track: playlist.tracks.first, side: Metrics.rowArtwork)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.displayName).lineLimit(2)
                Text(songCount(playlist.tracks.count))
                    .font(.subheadline)
                    .foregroundStyle(Color.waveSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

/// Asks for a name, then hands it to `create`.
struct NewPlaylistButton: View {
    let create: (String) -> Void

    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        Button {
            name = ""
            isNaming = true
        } label: {
            NewPlaylistLabel(title: L("New Playlist", "Новый плейлист"), symbol: "plus")
        }
        .buttonStyle(.plain)
        .playlistNameAlert(L("New Playlist", "Новый плейлист"), isPresented: $isNaming, name: $name, confirm: L("Create", "Создать"), fallback: L("New Playlist", "Новый плейлист"), action: create)
    }
}

struct NewPlaylistLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: Metrics.artworkRadius(for: Metrics.rowArtwork), style: .continuous)
                .fill(Color.waveControl)
                .frame(width: Metrics.rowArtwork, height: Metrics.rowArtwork)
                .overlay { Image(systemName: symbol).font(.title3.bold()) }
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

extension View {
    /// `fallback` is used when the field is left empty.
    func playlistNameAlert(
        _ title: String, isPresented: Binding<Bool>, name: Binding<String>, confirm: String, fallback: String,
        action: @escaping (String) -> Void
    ) -> some View {
        alert(title, isPresented: isPresented) {
            TextField(L("Playlist Name", "Название плейлиста"), text: name)
            Button(L("Cancel", "Отмена"), role: .cancel) {}
            Button(confirm) {
                let typed = name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                action(typed.isEmpty ? fallback : typed)
            }
        }
    }
}
