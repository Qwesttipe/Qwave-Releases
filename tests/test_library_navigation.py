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
    def test_idle_search_only_surfaces_recent_queries(self):
        screen = source('Features/Browse/SearchView')
        landing = screen.split('struct SearchLanding: View')[1].split('private struct ScopeChips')[0]
        self.assertIn('recentSearches', landing)
        self.assertIn('clearRecentSearches', landing)
        self.assertEqual(re.findall(r'LazyVGrid|shortcut\(|\bmoods\b|По настроению|\.podcasts\b',landing), [])
        self.assertIn('.recognition',screen)
        self.assertIn('.podcasts',source('Features/Library/LibraryView'))

    def test_tabs_have_a_route_back(self):
        for screen in ['Browse/SearchView','Stats/StatsView','Library/LibraryView']:
            with self.subTest(screen=screen):
                self.assertTrue('TabBackButton' in source('Features/'+screen))
        self.assertIn('NavigationStack', source('Features/Root/RootView'))

    def test_artist_entry_points_do_not_exclude_imports(self):
        for screen in ['Browse/HomeView','Library/LibraryView','Library/SavedArtistsView']:
            with self.subTest(screen=screen):
                text = source('Features/'+screen)
                self.assertFalse('library.savedArtists' in text)
                self.assertTrue('libraryArtists' in text)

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
    def test_old_imports_collaborations_missing_ids_and_removal(self):
        swift(['Contracts/Catalog','Features/Library/LibraryArtists'], r'''
let a = ArtistRef(id: "one", name: "One")
let b = ArtistRef(id: "two", name: "Two")
let c = ArtistRef(id: "third", name: "Two")
let noID = ArtistRef(name: "Unknown")
let invalid = ArtistRef(id: "   ", name: "   ")
let known = ArtistSummary(id: "one", name: "One", artworkURL: URL(string:"test://portrait"))
let duet = Track(id:"duet",title:"Duet",artists:[a,b], artworkURL: URL(string:"test://duet"))
let unnamed = Track(id:"local",title:"Local",artists:[noID,invalid,ArtistRef(name:" one ")])
let episode = Track(id:"episode",title:"Speech",artists:[ArtistRef(id:"talk",name:"Show")],podcast:PodcastRef(title:"Show"))
let solo = Track(id:"end",title:"Solo",artists:[c])
let album = AlbumSummary(id:"album", title:"Album", artists:[ArtistRef(id:"four",name:"Four")])
let old = Array(repeating: duet, count: 520) + [episode, solo, unnamed]
let all = LibraryArtists(saved:[known], liked:[duet], playlists:Array(repeating:[], count:13)+[old], albums:[album])
precondition(all.count == 5)
precondition(all.saved == [known])
precondition(Set(all.others.compactMap(\.catalogID)) == ["two","third","four"])
precondition(all.others.filter { $0.catalogID == nil }.map(\.name) == ["Unknown"])
precondition(all.others.first(where: { $0.catalogID == "two" })?.artworkURL == duet.artworkURL)
let afterUnsave = LibraryArtists(playlists:[[duet]])
precondition(afterUnsave.saved.isEmpty && afterUnsave.count == 2)
precondition(LibraryArtists(saved:[known]).count == 1)
precondition(LibraryArtists().count == 0)
precondition(LibraryArtists(liked:[duet],playlists:[[duet,duet]]).count == 2)
precondition(LibraryArtists.songs(named:"unknown",liked:[unnamed],playlists:[[unnamed,episode,solo]]).map(\.id) == ["local"])
''')
