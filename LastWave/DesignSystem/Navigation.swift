import Observation
import SwiftUI

/// Root pages use the same accessible, 44-point target. Pushed screens keep the native back button.
struct TabBackButton: View {
    @Environment(Navigator.self) private var navigator
    var action: (@MainActor () -> Void)? = nil

    var body: some View {
        Button {
            if let action { action() } else { navigator.previousTab() }
        } label: {
            Label(L("Back", "Назад"), systemImage: "chevron.backward")
        }
        .buttonStyle(WaveCircleStyle(isGlass: true))
    }
}

enum Route: Hashable {
    case album(AlbumSummary)
    case artist(ArtistSummary)
    case playlist(PlaylistSummary)
    case userPlaylist(UserPlaylist.ID)
    case likedSongs, recentSongs, history, savedAlbums, savedArtists, myPlaylists
    case settings, profile, equalizer, headphones, mixing, scrobbling, accounts, importing
    /// Playlists of a connected account, to import from.
    case accountPlaylists(MusicService)
    case podcasts, recognition, jam
    case podcast(PodcastShow)
}

/// Where the user is. Views get it with `@Environment(Navigator.self)`.
@MainActor
@Observable
final class Navigator {
    private var tabs = TabHistory()
    var tab: AppTab {
        get { tabs.current }
        set { tabs.visit(newValue) }
    }

    func previousTab() { tabs.back() }

    var paths: [AppTab: [Route]] = [:]
    var isNowPlayingOpen = false
    /// Songs waiting for the "Add to Playlist" sheet.
    var playlistPicker: PlaylistPicker?
    /// The song whose video is on screen.
    var video: Track?
    /// Text in the search field; set it to open Search with results.
    var searchQuery = ""
    /// Opens the page that shares lyrics, for screenshots.
    var sharesLyrics = false
    /// Opens the page with the source and the translation of the lyrics.
    var showsLyricsOptions = false
    /// Opens Stats at its last cards, for screenshots.
    var showsStatsEnd = false
    /// The room of an invitation that was opened.
    var jamCode = ""
    /// Sheet Now Playing opens with, set by screenshots.
    var nowPlayingPanel: NowPlayingPanel?

    struct PlaylistPicker: Identifiable {
        let id = UUID()
        let tracks: [Track]
    }

    enum NowPlayingPanel: Hashable { case lyrics, queue }

    /// Pushes on the current tab and closes the player if it is covering it.
    func open(_ route: Route) {
        isNowPlayingOpen = false
        paths[tab, default: []].append(route)
    }

    /// Goes back to the import page when it is under the current one.
    func showImport() {
        if let index = paths[tab]?.lastIndex(of: .importing) {
            paths[tab]?.removeSubrange((index + 1)...)
        } else {
            open(.importing)
        }
    }

    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 }
    }
}

extension View {
    /// Attach once per `NavigationStack`.
    func routeDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .album(let album): AlbumView(summary: album)
            case .artist(let artist): ArtistView(summary: artist)
            case .playlist(let playlist): PlaylistView(summary: playlist)
            case .userPlaylist(let id): UserPlaylistView(id: id)
            case .likedSongs: LikedSongsView()
            case .recentSongs: RecentSongsView()
            case .history: HistoryView()
            case .myPlaylists: MyPlaylistsView()
            case .savedAlbums: SavedAlbumsView()
            case .savedArtists: SavedArtistsView()
            case .settings: SettingsView()
            case .profile: ProfileView()
            case .equalizer: EqualizerView()
            case .headphones: HeadphonesView()
            case .mixing: MixingView()
            case .scrobbling: ScrobblingView()
            case .accounts: AccountsView()
            case .importing: ImportView()
            case .accountPlaylists(let service): AccountPlaylistsView(service: service)
            case .podcasts: PodcastsView()
            case .podcast(let show): PodcastView(show: show)
            case .recognition: RecognitionView()
            case .jam: JamView()
            }
        }
    }
}
