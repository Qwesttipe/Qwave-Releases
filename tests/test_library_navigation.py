"""Library and navigation regressions. Use Swift models on macOS, UI inventory on Windows too."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

APP = Path(__file__).resolve().parents[1] / 'LastWave'


def source(file):
    return (APP / (file + '.swift')).read_text(encoding="utf-8")


def swift(files, assertions):
    with tempfile.TemporaryDirectory() as d:
        main = Path(d) / 'main.swift'
        main.write_text('import Foundation\n' + assertions, encoding='utf-8')
        exe = Path(d) / 'regression'
        subprocess.run(['swiftc','-swift-version','6',*[str(APP / (file+'.swift')) for file in files],
                        str(main),'-o',str(exe)],check=True)
        subprocess.run([str(exe)],check=True)


class LibraryNavigation(unittest.TestCase):
    def test_playlist_delete_requires_explicit_menu_and_identifiable_confirmation(self):
        for file in ('MyPlaylistsView','UserPlaylistView'):
            view = source('Features/Library/'+file)
            self.assertNotRegex(view, r'\.swipeActions|\.onDelete\(')
            self.assertIn('Menu(', view)
            self.assertIn('.confirmationDialog(', view)
            self.assertIn('playlist.deletionPrompt', view)
            self.assertEqual(view.count('.deletePlaylist('), 1)
        screen = source('Features/Accounts/ImportView')
        self.assertIn('selectDestination(match.id)',screen)
        self.assertIn('selectDestination(nil)',screen)
        self.assertIn('songCount(match.tracks.count)',screen)
        view = source('Features/Library/UserPlaylistView')
        self.assertNotIn('showsRecovery = true',view.split('.toolbar {')[0])
        self.assertEqual(view.count('showsRecovery = true'),1)

    def test_idle_search_only_surfaces_recent_queries(self):
        screen = source('Features/Browse/SearchView')
        landing = screen.split('struct SearchLanding: View')[1].split('private struct ScopeChips')[0]
        self.assertIn('recentSearches', landing)
        self.assertIn('clearRecentSearches', landing)
        self.assertEqual(re.findall(r'LazyVGrid|shortcut\(|\bmoods\b|По настроению|\.podcasts\b',landing), [])
        self.assertIn('.recognition',screen)

    def test_tabs_have_a_route_back(self):
        for screen in ['Browse/SearchView','Stats/StatsView','Library/LibraryView']:
            with self.subTest(screen=screen):
                self.assertTrue('TabBackButton' in source('Features/'+screen))
        self.assertIn('NavigationStack', source('Features/Root/RootView'))

    def test_artist_counts_and_list_use_subscriptions_only(self):
        for screen in ['Browse/HomeView','Library/LibraryView']:
            with self.subTest(screen=screen):
                tile = next(line for line in source('Features/'+screen).splitlines() if '.savedArtists,' in line or 'to: .savedArtists)' in line)
                self.assertIn('library.savedArtists.count', tile)
        directory = source('Features/Library/SavedArtistsView')
        self.assertEqual(set(re.findall(r'\blibrary\.(\w+)', directory)), {'savedArtists', 'setSaved'})
        self.assertIn('Отписаться', directory)
        controls = source('Features/Browse/CatalogActions')
        for label in ('"Follow", "Подписаться"', '"Unfollow", "Отписаться"'):
            self.assertTrue(label in controls, label)
        self.assertNotIn('catalogArtists', source('Features/Browse/HomeRecommendations'))

    def test_library_playlist_card_keeps_management_and_history(self):
        library = source('Features/Library/LibraryView')
        routes = dict(re.findall(r'case \.(\w+)(?:\([^)]*\))?: (\w+)\(', source('DesignSystem/Navigation')))
        cards = dict(re.findall(r'[Tt]ile\(\s*L\("[^"]+", "([^"]+)"\).*?to: \.(\w+)', library, re.S))
        self.assertNotIn('Подкасты', cards)
        self.assertEqual(cards.get('Мои плейлисты'), 'myPlaylists')
        self.assertEqual(routes[cards['История']], 'HistoryView')
        self.assertNotIn('NewPlaylistButton', library)
        playlists = source('Features/Library/' + routes[cards['Мои плейлисты']])
        self.assertIn('.importing', playlists)
        self.assertIn('createPlaylist', playlists)
        self.assertIn('.userPlaylist(playlist.id)', playlists)
        self.assertIn('deletePlaylist', playlists)
        self.assertIn('renamePlaylist', source('Features/Library/' + routes['userPlaylist']))

    def test_home_opens_recent_and_preserves_recommendations(self):
        home = source('Features/Browse/HomeView')
        sections = re.findall(r'^\s*(QuickAccess|HomeRecommendations|let seeds)\b', home, re.M)
        self.assertEqual(sections[:3], ['QuickAccess', 'HomeRecommendations', 'let seeds'])
        recent = [row for row in home.splitlines() if '"Недавнее"' in row]
        self.assertEqual(len(recent), 1)
        self.assertIn('recentSongs.count', recent[0])
        self.assertIn('.recentSongs,', recent[0])
        self.assertNotIn('.history, width', home)
        self.assertIn('case .recentSongs: RecentSongsView()', source('DesignSystem/Navigation'))

    @unittest.skipUnless(shutil.which('swiftc'), 'Requires Swift')
    def test_history_returns_to_previous_tab_without_a_loop(self):
        swift(['DesignSystem/TabHistory'], r'''
var history = TabHistory()
precondition(history.current == .home)
history.visit(.library)
history.visit(.stats)
history.visit(.search)
history.visit(.search)
history.back()
precondition(history.current == .stats)
history.back()
precondition(history.current == .library)
history.visit(.search)
history.visit(.library)
history.back()
precondition(history.current == .search)
history.back()
precondition(history.current == .home)
history.visit(.stats)
history.visit(.home)
history.back()
precondition(history.current == .home)
precondition(TabHistory.clearsSearch(query: "A", focused: false))
precondition(TabHistory.clearsSearch(query: "", focused: true))
precondition(!TabHistory.clearsSearch(query: "", focused: false))
''')

    @unittest.skipUnless(shutil.which('swiftc'), 'Requires Swift')
    def test_recent_songs_replays_podcasts_and_limit(self):
        swift(['Contracts/Catalog', 'Features/Library/RecentSongs'], r'''
let songs = (1...25).map { Track(id: String($0), title: "Song", artists: []) }
let episode = Track(id: "episode", title: "Talk", artists: [], podcast: PodcastRef(title: "Talk"))
precondition(mostRecentSongs(in: [Track]()).isEmpty)
precondition(mostRecentSongs(in: [episode]).isEmpty)
precondition(mostRecentSongs(in: [episode, songs[0], songs[1], songs[0]]) == [songs[0], songs[1]])
var replay = songs[1]
replay.title = "Updated"
let history = [replay, episode] + Array(repeating: songs[0], count: 70) + songs
let recent = mostRecentSongs(in: history.lazy)
precondition(recent.first == replay)
precondition(recent.map(\.id) == ["2","1","3","4","5","6","7","8","9","10",
                                  "11","12","13","14","15","16","17","18","19","20"])
''')
