import SwiftUI

struct LikedSongsView: View {
    @Environment(AppServices.self) private var services
    @State private var sort = SongSort.original

    var body: some View {
        let liked = services.library.liked
        Group {
            if liked.isEmpty {
                ContentUnavailableView(
                    L("No Liked Songs", "Любимых треков пока нет"), systemImage: "heart",
                    description: Text(L("Songs you like will appear here.", "Здесь появятся треки, которые вам понравились."))
                )
            } else {
                SongList(tracks: liked, sort: sort) { offsets in
                    for index in offsets { services.library.setLiked(liked[index], false) }
                } header: {
                    EmptyView()
                }
                .toolbar {
                    SongSortPicker(sort: $sort, originalName: L("Recently Added", "Недавно добавленные"))
                }
            }
        }
        .wavePage()
        .navigationTitle(L("Liked Songs", "Любимые треки"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
