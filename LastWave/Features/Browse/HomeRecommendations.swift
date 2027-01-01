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
    @Binding var selectedMix: ArtistMix?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if !local.artists.isEmpty {
            row(L("Artists", "Исполнители")) {
                ForEach(local.artists) { artist in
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

    var body: some View {
        TrackPlaybackList(tracks: mix.tracks)
            .navigationTitle(mix.title)
    }
}
