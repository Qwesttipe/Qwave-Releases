import SwiftUI

/// Library arrays share storage until edited. Rebuild only on changes to these lists,
/// independently of playback, pagination, device rotation and opening a mix.
struct DiscoveryInputs: Equatable {
    let saved: [ArtistSummary]
    let liked: [Track]
    let history: [HistoryEntry]
    let playlists: [UserPlaylist]
    let albums: [AlbumSummary]

    @MainActor
    init(_ library: any LibraryStoring) {
        saved = library.savedArtists
        liked = library.liked
        history = library.history
        playlists = library.playlists
        albums = library.savedAlbums
    }

    func recommendations() -> HomeDiscovery {
        HomeDiscovery(saved: saved, liked: liked, recent: history.prefix(120).map(\.track),
                      playlists: playlists.prefix(12).map(\.tracks), albums: albums)
    }
}

struct HomeRecommendations: View {
    let local: HomeDiscovery
    let model: HomeModel?
    @Binding var selectedMix: ArtistMix?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let artists = local.artists.isEmpty ? HomeDiscovery.catalogArtists(in: model?.shelves ?? []) : local.artists
        if !artists.isEmpty {
            row(L("Artists", "Исполнители")) {
                ForEach(artists) { artist in
                    let side = typeSize.isAccessibilitySize ? Metrics.cardArtwork : 2 * Metrics.rowArtwork
                    NavigationLink(value: Route.artist(artist)) {
                        VStack(spacing: 8) {
                            Artwork(url: artist.artworkURL, side: side, isCircle: true)
                            Text(artist.name)
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        }
                        .frame(width: side)
                        .contentShape(.rect)
                    }
                    .buttonStyle(WaveCardStyle())
                    .accessibilityLabel(artist.name)
                    .accessibilityHint(L("Opens artist and songs", "Открывает страницу исполнителя с треками"))
                    .itemActions(.artist(artist))
                }
            }
        }
        if !local.mixes.isEmpty {
            row(L("Made for You", "Миксы для вас")) {
                ForEach(local.mixes) { mix in
                    let side = typeSize.isAccessibilitySize ? Metrics.detailArtwork : Metrics.cardArtwork
                    Button { selectedMix = mix } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Artwork(url: mix.tracks.first?.artworkURL, side: side)
                                .overlay(alignment: .bottomLeading) {
                                    Image(systemName: "waveform")
                                        .font(.headline)
                                        .padding(8)
                                        .background(.regularMaterial, in: .circle)
                                        .padding(8)
                                        .accessibilityHidden(true)
                                }
                            Text(mix.title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            Text(songCount(mix.tracks.count)).font(.footnote).foregroundStyle(Color.waveSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(width: side, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(WaveCardStyle())
                    .accessibilityHint(L("Opens the track list", "Открывает список треков"))
                }
            }
        }
    }

    private func row<Cards: View>(_ title: String, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WaveSectionTitle(title).padding(.horizontal, Metrics.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Metrics.gridGap, content: cards)
                    .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .safeAreaPadding(.horizontal, Metrics.margin)
        }
    }
}

private extension ArtistMix {
    var title: String { L("\(name) Mix", "\(name): микс") }
}

struct ArtistMixView: View {
    let mix: ArtistMix
    var body: some View { ArtistTrackList(title: mix.title, tracks: mix.tracks) }
}

struct ArtistTrackList: View {
    let title: String
    let tracks: [Track]
    @Environment(AppServices.self) private var services

    var body: some View {
        List {
            PlayButtons(tracks: tracks)
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                TrackRow(track: track) { services.player.play(tracks, startingAt: index) }
                    .cardRow(index: index, count: tracks.count, isPadded: true)
                    .queueSwipe(track, player: services.player)
            }
        }
        .waveList()
        .wavePage()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
