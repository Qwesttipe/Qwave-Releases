import SwiftUI

/// The page of an album or playlist: cover, Play, songs, total time.
struct SongCollectionView: View {
    /// What the page was opened with; shown until the full page has loaded.
    let item: CatalogItem

    private struct Page: Sendable {
        var item: CatalogItem
        var tracks: [Track]
        var about: String?
    }

    @Environment(AppServices.self) private var services
    @Environment(Navigator.self) private var navigator
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var page: Page?

    private var shown: CatalogItem { page?.item ?? item }
    private var tracks: [Track] { page?.tracks ?? [] }

    private var artists: [ArtistRef] {
        if case .album(let album) = shown { album.artists } else { [] }
    }

    private var isAlbum: Bool { if case .album = item { true } else { false } }

    var body: some View {
        CoverPage(artworkURL: shown.artworkURL, title: shown.title) { gap in
            List {
                header
                    .padding(.top, gap)
                    .padding(.bottom, Metrics.gridGap)
                    .bareListRow()
                if page == nil {
                    loader.bareListRow()
                } else if tracks.isEmpty {
                    ContentUnavailableView(L("No Songs", "Нет треков"), systemImage: "music.note.list").bareListRow()
                } else {
                    songs
                    if let length = SongTotals.length(of: tracks) {
                        Text(length)
                            .font(.footnote)
                            .foregroundStyle(Color.waveSecondary)
                            .padding(.vertical, Metrics.gridGap)
                            .bareListRow()
                    }
                }
            }
            .listStyle(.plain)
            .listRowSpacing(Metrics.connectedGap)
            .environment(\.defaultMinListRowHeight, 0)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                SaveButton(item: shown) { $0(tracks) }.disabled(tracks.isEmpty && !isAlbum)
                Menu(L("More", "Ещё"), systemImage: "ellipsis") { moreMenu }
            }
        }
    }

    private var loader: some View {
        let catalog = services.catalog
        let item = self.item
        return LoadingView {
            switch item {
            case .album(let album):
                var detail = try await catalog.album(id: album.id)
                // Keeps the picture already on screen instead of fetching it again at another size.
                detail.summary.artworkURL = album.artworkURL ?? detail.summary.artworkURL
                return Page(item: .album(detail.summary), tracks: detail.tracks, about: detail.description)
            case .playlist(let playlist):
                var detail = try await catalog.playlist(id: playlist.id)
                detail.summary.artworkURL = playlist.artworkURL ?? detail.summary.artworkURL
                return Page(item: .playlist(detail.summary), tracks: detail.tracks, about: detail.description)
            case .track, .artist:
                return Page(item: item, tracks: try await catalog.tracks(of: item))
            }
        } content: { loaded in
            Color.clear.onAppear { page = loaded }
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.cardArtwork)
    }

    private var songs: some View {
        ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
            TrackRow(track: track, leading: isAlbum ? .number(index + 1) : .artwork) {
                services.player.play(tracks, startingAt: index)
            }
            .tintedListRow(index: index, count: tracks.count)
            .queueSwipe(track, player: services.player)
        }
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        if sizeClass == .regular {
            HStack(spacing: Metrics.sectionGap) {
                Artwork(url: shown.artworkURL, side: Metrics.detailArtwork)
                details
            }
        } else {
            details
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Metrics.gridGap) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(shown.title).waveFont(.display).accessibilityAddTraits(.isHeader)
                    if shown.isExplicit { ExplicitBadge() }
                }
                if !artists.isEmpty { artistButton.font(.title3.weight(.semibold)) }
                Text(meta).font(.subheadline).foregroundStyle(Color.waveSecondary)
            }
            PlayBar(tracks: tracks)
            if let text = page?.about {
                ExpandableText(text: text).font(.footnote).foregroundStyle(Color.waveSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var artistButton: some View {
        let linked = artists.filter { $0.id != nil }
        let label = Text(artists.line).padding(.vertical, 10).contentShape(.rect).padding(.vertical, -10)
        if linked.isEmpty {
            Text(artists.line)
        } else if linked.count == 1 {
            Button { open(linked[0]) } label: { label }.buttonStyle(.plain)
        } else {
            Menu { artistMenu(linked) } label: { label }.buttonStyle(.plain)
        }
    }

    private func artistMenu(_ linked: [ArtistRef]) -> some View {
        ForEach(linked, id: \.self) { artist in
            Button(artist.name, systemImage: "music.mic") { open(artist) }
        }
    }

    private func open(_ artist: ArtistRef) {
        guard let id = artist.id else { return }
        navigator.open(.artist(ArtistSummary(id: id, name: artist.name)))
    }

    /// For example "Album · 2026 · 12 songs".
    private var meta: String {
        var parts = [shown.labelledCaption]
        if case .album(let album) = shown { parts = [L("Album", "Альбом")] + [album.year].compactMap(\.self) }
        // The catalogue's playlist lines often hold the count already.
        let hasCount = ["song", "трек", "песн", "композиц"].contains { parts[0].localizedCaseInsensitiveContains($0) }
        if !tracks.isEmpty, !hasCount { parts.append(songCount(tracks.count)) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var moreMenu: some View {
        Section {
            Button(L("Play Next", "Слушать дальше"), systemImage: "text.line.first.and.arrowtriangle.forward") { services.player.playNext(tracks) }
            Button(L("Add to Queue", "В очередь"), systemImage: "text.line.last.and.arrowtriangle.forward") { services.player.append(tracks) }
            Button(L("Add to Playlist…", "В плейлист…"), systemImage: "text.badge.plus") { navigator.playlistPicker = .init(tracks: tracks) }
        }
        .disabled(tracks.isEmpty)
        Section {
            artistMenu(artists.filter { $0.id != nil })
            if let link = shown.link { ShareLink(item: link) }
        }
    }
}

enum SongTotals {
    /// For example "1 hour, 12 minutes"; nil when no length is known.
    static func length(of tracks: [Track]) -> String? {
        let seconds = tracks.reduce(0) { $0 + ($1.duration ?? 0) }
        guard seconds > 0 else { return nil }
        return Duration.seconds(max(60, seconds)).formatted(
            .units(allowed: [.hours, .minutes], width: .wide).locale(QwaveLanguage.current.locale)
        )
    }
}
